/*
 * reclaim-recorder DIRECTORY: record what the kernel does while memory is
 * reclaimed. It keeps everything in locked memory until the state is over, so
 * that it never waits for the disk while memory is short.
 */
#include <bpf/bpf.h>
#include <bpf/libbpf.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include "reclaim-recorder.h"
#include "reclaim-recorder.skel.h"

#define KEEP 900	/* seconds in the ring */
#define MANY 1000	/* attempts a second */
#define CALM 10		/* seconds without the state that end a capture */
#define LONGEST 600	/* seconds a capture lasts at most */
#define PAUSE 3600	/* seconds between two captures */
#define CAPTURES 5	/* files kept of each kind: "other", and the rest */
#define TRACES 3
#define TRACE_SIZE (1 << 20)

static const char *const names[COUNTERS] = {
	"attempts", "fruitless", "noio", "noio_fruitless", "skipped", "aged", "turned_away"
};
struct second {
	time_t at;
	double length;
	unsigned long long n[COUNTERS];
};
static struct second ring[KEEP];
static char traces[TRACES][TRACE_SIZE];
static size_t trace_length[TRACES];
static struct { unsigned long long count, ip[DEPTH]; } stack[STACKS];
static struct symbol { unsigned long long ip, start; char name[64]; } symbol[STACKS * DEPTH];

static double now(void)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec + t.tv_nsec / 1e9;
}

static void total(struct reclaim_recorder_bpf *s, unsigned long long *n)
{
	memset(n, 0, COUNTERS * sizeof(*n));
	for (int c = 0; c < CPUS; c++)
		for (int k = 0; k < COUNTERS; k++)
			n[k] += __atomic_load_n(&s->bss->rows[c].n[k], __ATOMIC_RELAXED);
}

/* The kernel log from here on: one record a read, never waiting for the next. */
static void read_log(int log, int slot)
{
	size_t used = 0;

	while (used + 8192 < TRACE_SIZE) {
		ssize_t n = read(log, traces[slot] + used, 8192);

		if (n > 0)
			used += n;
		else if (n < 0 && errno == EPIPE)
			continue; /* overwritten before it was read: go on with the oldest left */
		else
			break;
	}
	trace_length[slot] = used;
}

static int by_ip(const void *a, const void *b)
{
	const unsigned long long *x = a, *y = b;

	return (*x > *y) - (*x < *y);
}

static size_t name_stacks(struct reclaim_recorder_bpf *s, int *kept)
{
	int counts = bpf_map__fd(s->maps.stack_count), all = bpf_map__fd(s->maps.stacks);
	unsigned id, *last = NULL;
	size_t n = 0;
	unsigned long long at;
	char line[512], name[128];
	FILE *f;

	*kept = 0;
	while (*kept < STACKS && !bpf_map_get_next_key(counts, last, &id)) {
		memset(&stack[*kept], 0, sizeof(stack[0]));
		if (!bpf_map_lookup_elem(counts, &id, &stack[*kept].count) &&
		    !bpf_map_lookup_elem(all, &id, stack[*kept].ip)) {
			for (int i = 0; i < DEPTH && stack[*kept].ip[i]; i++)
				symbol[n++] = (struct symbol){ .ip = stack[*kept].ip[i] };
			++*kept;
		}
		last = &id;
	}
	qsort(symbol, n, sizeof(symbol[0]), by_ip);
	f = fopen("/proc/kallsyms", "re");
	while (f && fgets(line, sizeof(line), f)) {
		size_t lo = 0, hi = n;

		if (sscanf(line, "%llx %*c %127s", &at, name) != 2)
			continue;
		while (lo < hi) { /* the first address at or after this symbol */
			size_t mid = (lo + hi) / 2;

			if (symbol[mid].ip < at)
				lo = mid + 1;
			else
				hi = mid;
		}
		if (lo < n && at >= symbol[lo].start) {
			symbol[lo].start = at;
			snprintf(symbol[lo].name, sizeof(symbol[lo].name), "%.63s", name);
		}
	}
	if (f)
		fclose(f);
	for (size_t i = 1; i < n; i++)
		if (symbol[i].start < symbol[i - 1].start) {
			symbol[i].start = symbol[i - 1].start;
			memcpy(symbol[i].name, symbol[i - 1].name, sizeof(symbol[i].name));
		}
	return n;
}

static int kept_files(int dir, const char *kind)
{
	int n = 0, fd = openat(dir, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	DIR *d = fd < 0 ? NULL : fdopendir(fd);

	for (struct dirent *e; d && (e = readdir(d));)
		n += !strncmp(e->d_name, kind, strlen(kind));
	if (d)
		closedir(d);
	return n;
}

/* Without the counters of aging if this kernel has no such function to attach to. */
static struct reclaim_recorder_bpf *start(void)
{
	for (int aging = 1; aging >= 0; aging--) {
		struct reclaim_recorder_bpf *s = reclaim_recorder_bpf__open();

		if (!s)
			return NULL;
		bpf_program__set_autoload(s->progs.aging, aging);
		if (!reclaim_recorder_bpf__load(s) && !reclaim_recorder_bpf__attach(s)) {
			fprintf(stderr, "recording%s\n", aging ? "" : " without the counters of aging");
			return s;
		}
		reclaim_recorder_bpf__destroy(s);
	}
	return NULL;
}

/*
 * no-io: at least 80 % of the fruitless attempts come from callers that may
 * not start I/O, and at least 500 pages are skipped per attempt. other: under
 * 50 %, or under 100 pages. unclear: everything between. The skipped pages
 * include those of the background reclaim, which has no attempts of its own.
 * Returns whether the verdict is other; such files do not use up the rest.
 */
static int write_capture(struct reclaim_recorder_bpf *s, int dir, int seconds, int from)
{
	unsigned long long sum[COUNTERS] = { 0 };
	const char *verdict = "unclear";
	int other = 0;
	char file[64], stamp[32];
	double share, skipped;
	size_t symbols;
	int kept, fd;
	FILE *f;

	for (int i = from; i < seconds; i++) {
		struct second *r = &ring[i % KEEP];

		if (r->n[ATTEMPTS] > MANY * r->length && 2 * r->n[FRUITLESS] > r->n[ATTEMPTS])
			for (int k = 0; k < COUNTERS; k++)
				sum[k] += r->n[k];
	}
	share = sum[FRUITLESS] ? 100.0 * sum[NOIO_FRUITLESS] / sum[FRUITLESS] : 0;
	skipped = sum[ATTEMPTS] ? 1.0 * sum[SKIPPED] / sum[ATTEMPTS] : 0;
	if (share >= 80 && skipped >= 500)
		verdict = "no-io";
	else if (share < 50 || skipped < 100)
		other = 1;

	if (other)
		verdict = "other";

	strftime(stamp, sizeof(stamp), "%Y%m%dT%H%M%SZ", gmtime(&ring[from % KEEP].at));
	snprintf(file, sizeof(file), "%s-%s.txt", other ? "other" : "capture", stamp);
	fprintf(stderr, "%s: verdict %s, %.0f %% of the fruitless attempts without I/O, %.0f pages skipped per attempt\n",
		file, verdict, share, skipped);
	if (other && kept_files(dir, "other-") >= CAPTURES)
		return other;
	fd = openat(dir, file, O_CREAT | O_WRONLY | O_TRUNC | O_CLOEXEC, 0640);
	f = fd < 0 ? NULL : fdopen(fd, "w");
	if (!f) {
		perror(file);
		return other;
	}
	fprintf(f, "verdict %s\nfruitless_without_io_percent %.1f\nskipped_per_attempt %.1f\n\nseconds\n", verdict, share, skipped);
	for (int i = seconds > KEEP ? seconds - KEEP : 0; i < seconds; i++) {
		struct second *r = &ring[i % KEEP];

		fprintf(f, "{\"at\":%lld,\"length\":%.3f", (long long)r->at, r->length);
		for (int k = 0; k < COUNTERS; k++)
			fprintf(f, ",\"%s\":%llu", names[k], r->n[k]);
		fprintf(f, "}\n");
	}
	symbols = name_stacks(s, &kept);
	fprintf(f, "\ncallers, one in 64 fruitless attempts since the start\n");
	for (int i = 0; i < kept; i++) {
		fprintf(f, "%llu", stack[i].count);
		for (int k = 0; k < DEPTH && stack[i].ip[k]; k++) {
			struct symbol *hit = bsearch(&stack[i].ip[k], symbol, symbols, sizeof(symbol[0]), by_ip);

			fprintf(f, " %s", hit && hit->start ? hit->name : "?");
		}
		fprintf(f, "\n");
	}
	for (int i = 0; i < TRACES; i++) {
		fprintf(f, "\ntraces of all processors, %d\n", i + 1);
		fwrite(traces[i], 1, trace_length[i], f);
	}
	if (fclose(f))
		perror(file);
	return other;
}

int main(int argc, char **argv)
{
	int dir = argc == 2 ? open(argv[1], O_RDONLY | O_DIRECTORY | O_CLOEXEC) : -1;
	int trigger = open("/proc/sysrq-trigger", O_WRONLY | O_CLOEXEC);
	int log = open("/dev/kmsg", O_RDONLY | O_NONBLOCK | O_CLOEXEC);
	int seconds = 0, bad = 0, calm = 0, from = -1, traced = 0, done;
	unsigned long long before[COUNTERS], after[COUNTERS];
	struct sched_param first = { .sched_priority = 1 };
	struct reclaim_recorder_bpf *s;
	double last, quiet = 0;

	if (dir < 0 || trigger < 0 || log < 0) {
		fprintf(stderr, "usage: reclaim-recorder DIRECTORY, as root: %s\n", strerror(errno));
		return 1;
	}
	done = kept_files(dir, "capture-");
	if (done >= CAPTURES) {
		fprintf(stderr, "%d captures are kept; nothing more to record\n", done);
		return 0;
	}
	if (libbpf_num_possible_cpus() > CPUS) {
		fprintf(stderr, "more than %d processors\n", CPUS);
		return 1;
	}
	libbpf_set_print(NULL);
	s = start();
	if (!s) {
		fprintf(stderr, "not recording: this kernel does not take the BPF program: %s\n", strerror(errno));
		return 1;
	}
	if (mlockall(MCL_CURRENT | MCL_FUTURE) || sched_setscheduler(0, SCHED_FIFO, &first)) {
		perror("locking memory and priority");
		return 1;
	}
	total(s, before);
	last = now();
	while (done < CAPTURES) {
		struct second *r = &ring[seconds % KEEP];
		int state;

		usleep(1000000);
		total(s, after);
		r->length = now() - last;
		last += r->length;
		r->at = time(NULL);
		for (int k = 0; k < COUNTERS; k++)
			r->n[k] = after[k] - before[k];
		memcpy(before, after, sizeof(before));
		seconds++;
		state = r->n[ATTEMPTS] > MANY * r->length && 2 * r->n[FRUITLESS] > r->n[ATTEMPTS];

		if (from < 0) {
			bad = state ? bad + 1 : 0;
			if (bad < 2 || last < quiet)
				continue;
			from = seconds - 2;
			calm = traced = 0;
			memset(trace_length, 0, sizeof(trace_length));
		}
		calm = state ? 0 : calm + 1;
		if (traced < TRACES && (seconds - from - 2) % 5 == 0) {
			lseek(log, 0, SEEK_END);
			if (write(trigger, "l", 1) == 1)
				read_log(log, traced++);
		}
		if (calm < CALM && seconds - from < LONGEST)
			continue;
		done += !write_capture(s, dir, seconds, from);
		from = -1;
		bad = 0;
		last = now();
		total(s, before);
		quiet = last + PAUSE;
	}
	fprintf(stderr, "%d captures are kept; recording ends\n", done);
	return 0;
}
