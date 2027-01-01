/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * reclaim-recorder DIRECTORY: record what the kernel does while memory is
 * reclaimed. It counts in locked memory and never waits for the disk: a second
 * thread writes the files. It writes unfinished-*.txt while the state lasts, so
 * that a reset leaves the last one, and replaces it once the state is over.
 */
#include <bpf/bpf.h>
#include <bpf/libbpf.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <semaphore.h>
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
#define PAUSE 3600	/* seconds between two finished captures */
#define FIRST 5		/* seconds of the state before the first unfinished file */
#define AGAIN 10	/* seconds between two unfinished files */
#define CAPTURES 5	/* newest files kept of each kind */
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
/* What the writing thread works on. It owns this from `go` until `idle`. */
static struct job {
	struct second ring[KEEP];
	size_t trace_length[TRACES];
	int seconds, from, finished, save;
} job;
static struct reclaim_recorder_bpf *recorder;
static int dir;
static sem_t go, idle;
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

/* Keep the newest files of a kind: their names sort by time. */
static void prune(const char *kind)
{
	for (;;) {
		int n = 0, fd = openat(dir, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
		DIR *d = fd < 0 ? NULL : fdopendir(fd);
		char oldest[256] = "";

		for (struct dirent *e; d && (e = readdir(d));)
			if (!strncmp(e->d_name, kind, strlen(kind))) {
				n++;
				if (!*oldest || strcmp(e->d_name, oldest) < 0)
					snprintf(oldest, sizeof(oldest), "%s", e->d_name);
			}
		if (d)
			closedir(d);
		if (n <= CAPTURES || unlinkat(dir, oldest, 0))
			return;
	}
}

/*
 * no-io: at least 80 % of the fruitless attempts come from callers that may
 * not start I/O, and at least 500 pages are skipped per attempt. other: under
 * 50 %, or under 100 pages. unclear: everything between. The skipped pages
 * include those of the background reclaim, which has no attempts of its own.
 */
static void write_capture(void)
{
	const struct second *ring = job.ring;
	int seconds = job.seconds, from = job.from;
	unsigned long long sum[COUNTERS] = { 0 };
	const char *verdict = "unclear", *kind;
	char file[64], unfinished[64], stamp[32];
	double share, skipped;
	size_t symbols;
	int kept, fd;
	FILE *f;

	strftime(stamp, sizeof(stamp), "%Y%m%dT%H%M%SZ", gmtime(&ring[from % KEEP].at));
	snprintf(unfinished, sizeof(unfinished), "unfinished-%s.txt", stamp);
	if (!job.save) {
		unlinkat(dir, unfinished, 0);
		return;
	}
	for (int i = from; i < seconds; i++) {
		const struct second *r = &ring[i % KEEP];

		if (r->n[ATTEMPTS] > MANY * r->length && 2 * r->n[FRUITLESS] > r->n[ATTEMPTS])
			for (int k = 0; k < COUNTERS; k++)
				sum[k] += r->n[k];
	}
	share = sum[FRUITLESS] ? 100.0 * sum[NOIO_FRUITLESS] / sum[FRUITLESS] : 0;
	skipped = sum[ATTEMPTS] ? 1.0 * sum[SKIPPED] / sum[ATTEMPTS] : 0;
	if (share >= 80 && skipped >= 500)
		verdict = "no-io";
	else if (share < 50 || skipped < 100)
		verdict = "other";

	kind = !job.finished ? "unfinished-" : !strcmp(verdict, "other") ? "other-" : "capture-";
	snprintf(file, sizeof(file), "%s%s.txt", kind, stamp);
	fd = openat(dir, "writing", O_CREAT | O_WRONLY | O_TRUNC | O_CLOEXEC, 0640);
	f = fd < 0 ? NULL : fdopen(fd, "w");
	if (!f) {
		perror(file);
		return;
	}
	fprintf(f, "verdict %s\nfruitless_without_io_percent %.1f\nskipped_per_attempt %.1f\n\nseconds\n", verdict, share, skipped);
	for (int i = seconds > KEEP ? seconds - KEEP : 0; i < seconds; i++) {
		const struct second *r = &ring[i % KEEP];

		fprintf(f, "{\"at\":%lld,\"length\":%.3f", (long long)r->at, r->length);
		for (int k = 0; k < COUNTERS; k++)
			fprintf(f, ",\"%s\":%llu", names[k], r->n[k]);
		fprintf(f, "}\n");
	}
	symbols = name_stacks(recorder, &kept);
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
		fwrite(traces[i], 1, job.trace_length[i], f);
	}
	/* Under its name only once it is on the disk, so that a reset leaves the one before. */
	if (fflush(f) || fsync(fd) || renameat(dir, "writing", dir, file) || fsync(dir)) {
		perror(file);
		fclose(f);
		return;
	}
	fclose(f);
	if (job.finished)
		unlinkat(dir, unfinished, 0);
	prune(kind);
	fprintf(stderr, "%s: verdict %s, %.0f %% of the fruitless attempts without I/O, %.0f pages skipped per attempt\n",
		file, verdict, share, skipped);
}

static void *writer(void *unused)
{
	for (;;) {
		sem_wait(&go);
		write_capture();
		sem_post(&idle);
	}
	return unused;
}

/* Give the writing thread its own copy; it must be idle. */
static void hand_over(int seconds, int from, int finished, int save)
{
	memcpy(job.ring, ring, sizeof(ring));
	memcpy(job.trace_length, trace_length, sizeof(trace_length));
	job.seconds = seconds;
	job.from = from;
	job.finished = finished;
	job.save = save;
	sem_post(&go);
}

int main(int argc, char **argv)
{
	int trigger = open("/proc/sysrq-trigger", O_WRONLY | O_CLOEXEC);
	int log = open("/dev/kmsg", O_RDONLY | O_NONBLOCK | O_CLOEXEC);
	int seconds = 0, bad = 0, calm = 0, from = -1, traced = 0, due = 0;
	unsigned long long before[COUNTERS], after[COUNTERS];
	struct sched_param first = { .sched_priority = 1 };
	struct reclaim_recorder_bpf *s;
	double last, quiet = 0;
	pthread_attr_t small;
	pthread_t thread;

	dir = argc == 2 ? open(argv[1], O_RDONLY | O_DIRECTORY | O_CLOEXEC) : -1;
	if (dir < 0 || trigger < 0 || log < 0) {
		fprintf(stderr, "usage: reclaim-recorder DIRECTORY, as root: %s\n", strerror(errno));
		return 1;
	}
	if (libbpf_num_possible_cpus() > CPUS) {
		fprintf(stderr, "more than %d processors\n", CPUS);
		return 1;
	}
	libbpf_set_print(NULL);
	recorder = s = start();
	if (!s) {
		fprintf(stderr, "not recording: this kernel does not take the BPF program: %s\n", strerror(errno));
		return 1;
	}
	if (mlockall(MCL_CURRENT | MCL_FUTURE) || sched_setscheduler(0, SCHED_FIFO, &first)) {
		perror("locking memory and priority");
		return 1;
	}
	/* A small stack, since all of it is locked in memory. */
	if (sem_init(&go, 0, 0) || sem_init(&idle, 0, 1) || pthread_attr_init(&small) ||
	    pthread_attr_setstacksize(&small, 1 << 18) || pthread_create(&thread, &small, writer, NULL)) {
		fprintf(stderr, "no thread to write the files\n");
		return 1;
	}
	total(s, before);
	last = now();
	for (;;) {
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
			if (bad < 2)
				continue;
			from = seconds - 2;
			calm = traced = 0;
			due = from + FIRST;
			memset(trace_length, 0, sizeof(trace_length));
		}
		calm = state ? 0 : calm + 1;
		if (traced < TRACES && (seconds - from - 2) % 5 == 0) {
			lseek(log, 0, SEEK_END);
			if (write(trigger, "l", 1) == 1)
				read_log(log, traced++);
		}
		if (calm < CALM && seconds - from < LONGEST) {
			/* A write that hangs does not stop the counting; the next one waits for it. */
			if (!calm && seconds >= due && !sem_trywait(&idle)) {
				hand_over(seconds, from, 0, 1);
				due = seconds + AGAIN;
			}
			continue;
		}
		sem_wait(&idle);
		hand_over(seconds, from, 1, last >= quiet);
		sem_wait(&idle);
		sem_post(&idle);
		from = -1;
		bad = 0;
		if (last >= quiet)
			quiet = now() + PAUSE;
		last = now();
		total(s, before);
	}
}
