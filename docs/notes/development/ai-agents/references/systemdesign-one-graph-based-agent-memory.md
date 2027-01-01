---
title: How to use AI agents better than 99% of people
source: https://newsletter.systemdesign.one/p/graph-based-agent-memory
publication: System Design Newsletter, issue #160
author: Neo Kim
---

[The article](https://newsletter.systemdesign.one/p/graph-based-agent-memory) explains why several agents that work on one project need a shared memory, and why a folder of documents or a vector database is not enough for that.
It uses Omnigraph as its example and covers the schema, storage in S3, atomic writes, a branch for each agent, access policies and queries that combine graph, keyword and vector search.
