/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Counts what direct memory reclaim does. The counters lie in a map the helper
 * reads without a system call, so reading them never asks for memory.
 */
#include <stdbool.h>
#include <linux/bpf.h>
#include <bpf/bpf_helpers.h>
#include <bpf/bpf_tracing.h>
#include <bpf/bpf_core_read.h>
#include "reclaim-recorder.h"

char LICENSE[] SEC("license") = "GPL";

#define PF_MEMALLOC_NOIO 0x00080000
#define ___GFP_IO 0x40

/* Only the fields read here; their places come from the running kernel. */
struct task_struct {
	unsigned int flags;
} __attribute__((preserve_access_index));
struct lru_gen_folio {
	unsigned long max_seq;
} __attribute__((preserve_access_index));
struct lruvec {
	struct lru_gen_folio lrugen;
} __attribute__((preserve_access_index));

struct row rows[CPUS];

struct {
	__uint(type, BPF_MAP_TYPE_LRU_HASH);
	__uint(max_entries, 8192);
	__type(key, __u32);
	__type(value, __u8);
} noio SEC(".maps");
struct {
	__uint(type, BPF_MAP_TYPE_STACK_TRACE);
	__uint(max_entries, STACKS);
	__uint(key_size, 4);
	__uint(value_size, DEPTH * 8);
} stacks SEC(".maps");
struct {
	__uint(type, BPF_MAP_TYPE_LRU_HASH);
	__uint(max_entries, STACKS);
	__type(key, __u32);
	__type(value, __u64);
} stack_count SEC(".maps");

static __always_inline void add(enum counter c, __u64 v)
{
	__u32 cpu = bpf_get_smp_processor_id();

	if (cpu < CPUS)
		__sync_fetch_and_add(&rows[cpu].n[c], v);
}

SEC("tp_btf/mm_vmscan_direct_reclaim_begin")
int BPF_PROG(begin, int order, unsigned int gfp)
{
	struct task_struct *task = (void *)bpf_get_current_task_btf();
	__u32 pid = bpf_get_current_pid_tgid();
	__u8 v = !(gfp & ___GFP_IO) || (BPF_CORE_READ(task, flags) & PF_MEMALLOC_NOIO);

	bpf_map_update_elem(&noio, &pid, &v, BPF_ANY);
	return 0;
}

SEC("tp_btf/mm_vmscan_direct_reclaim_end")
int BPF_PROG(end, unsigned long freed)
{
	__u32 pid = bpf_get_current_pid_tgid();
	__u8 *v = bpf_map_lookup_elem(&noio, &pid);
	bool restricted = v && *v;
	__u64 one = 1, *seen;
	__s32 id;

	add(ATTEMPTS, 1);
	if (restricted)
		add(NOIO, 1);
	if (freed)
		return 0;
	add(FRUITLESS, 1);
	if (restricted)
		add(NOIO_FRUITLESS, 1);

	/* where such attempts come from: every 64th */
	if (bpf_get_prandom_u32() & 63)
		return 0;
	id = bpf_get_stackid(ctx, &stacks, BPF_F_FAST_STACK_CMP);
	if (id < 0)
		return 0;
	seen = bpf_map_lookup_elem(&stack_count, &id);
	if (seen)
		__sync_fetch_and_add(seen, 1);
	else
		bpf_map_update_elem(&stack_count, &id, &one, BPF_ANY);
	return 0;
}

SEC("tp_btf/mm_vmscan_lru_isolate")
int BPF_PROG(isolate, int highest_zone, int order, unsigned long wanted,
	     unsigned long scanned, unsigned long skipped)
{
	add(SKIPPED, skipped);
	return 0;
}

SEC("fexit/try_to_inc_max_seq")
int BPF_PROG(aging, struct lruvec *lruvec, unsigned long seq, int swappiness,
	     unsigned char force, unsigned char done)
{
	if (done)
		add(AGED, 1);
	else if (BPF_CORE_READ(lruvec, lrugen.max_seq) == seq)
		add(TURNED_AWAY, 1);
	return 0;
}
