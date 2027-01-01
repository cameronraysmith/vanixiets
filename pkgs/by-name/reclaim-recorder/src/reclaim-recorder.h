/* SPDX-License-Identifier: GPL-2.0-only */
/* Shared by the kernel part and the helper. */
#define CPUS 256
#define STACKS 1024
#define DEPTH 40

enum counter {
	ATTEMPTS,     /* direct reclaims finished */
	FRUITLESS,    /* of them, those that freed nothing */
	NOIO,         /* attempts of callers that may not start I/O */
	NOIO_FRUITLESS,
	SKIPPED,      /* pages looked at and left, also by the background reclaim */
	AGED,         /* new generations made */
	TURNED_AWAY,  /* callers that found another one making the next generation */
	COUNTERS
};

/* One row of counters for each processor, so that no two write the same line. */
struct row {
	unsigned long long n[COUNTERS];
} __attribute__((aligned(64)));
