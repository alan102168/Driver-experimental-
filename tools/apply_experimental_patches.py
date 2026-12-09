from pathlib import Path

def once(path, old, new):
    p = Path(path)
    s = p.read_text()
    n = s.count(old)
    if n != 1:
        raise SystemExit(f"{path}: expected one anchor, found {n}")
    p.write_text(s.replace(old, new, 1))

once("plugin/nvmtl_pretranslate.h",
"typedef struct nvmtl_job { void (*fn)(void *); void *ctx; struct nvmtl_job *next; } nvmtl_job;\n",
"typedef struct nvmtl_job { void (*fn)(void *); void *ctx; struct nvmtl_job *next; } nvmtl_job;\n#define NVMTL_POOL_MAX_QUEUED 128\n")
once("plugin/nvmtl_pretranslate.h",
"    pthread_mutex_lock(&p->mu);\n    if (p->tail) p->tail->next = j; else p->head = j;\n",
"    pthread_mutex_lock(&p->mu);\n    /* Optional pretranslation yields to on-demand compilation when saturated. */\n    if (p->queued >= NVMTL_POOL_MAX_QUEUED) {\n        pthread_mutex_unlock(&p->mu);\n        free(j);\n        return -1;\n    }\n    if (p->tail) p->tail->next = j; else p->head = j;\n")
once("tools/test_pretranslate.c",
'    printf("%s (%d failed)\\n", fails ? "FAILED" : "ALL ARMS HOLD", fails);\n',
"    static nvmtl_pool p3; nvmtl_pool_init(&p3, 1, 0); p3.started = p3.max;\n"
"    int accepted = 0;\n"
"    for (int i = 0; i < NVMTL_POOL_MAX_QUEUED; i++)\n"
"        if (!nvmtl_pool_submit(&p3, bg_job, (void *)(intptr_t)i)) accepted++;\n"
"    int refused = nvmtl_pool_submit(&p3, bg_job, NULL);\n"
'    arm("the queue accepts exactly its waiting-job limit", accepted == NVMTL_POOL_MAX_QUEUED && refused == -1 && p3.queued == NVMTL_POOL_MAX_QUEUED);\n'
"    while (p3.head) { nvmtl_job *j = p3.head; p3.head = j->next; free(j); }\n"
"    p3.tail = NULL; p3.queued = 0;\n"
"    pthread_cond_destroy(&p3.work); pthread_cond_destroy(&p3.idle); pthread_mutex_destroy(&p3.mu);\n"
'    printf("%s (%d failed)\\n", fails ? "FAILED" : "ALL ARMS HOLD", fails);\n')
once("plugin/nvmtl_pretranslate.h",
"        e = calloc(1, sizeof *e); e->key = strdup(key); e->next = s->head; s->head = e;\n",
"        e = calloc(1, sizeof *e);\n        if (!e) { pthread_mutex_unlock(&s->mu); return -1; }\n"
"        e->key = strdup(key);\n"
"        if (!e->key) { free(e); pthread_mutex_unlock(&s->mu); return -1; }\n"
"        e->next = s->head; s->head = e;\n")
once("plugin/nvmtl_shared_wc.h",
"    s->size = size; s->pages = (size + NVMTL_SWC_PAGE - 1) / NVMTL_SWC_PAGE;\n",
"    s->size = size; s->pages = 1 + (size - 1) / NVMTL_SWC_PAGE;\n")
once("plugin/nvmtl_shared_wc.h",
"    size_t e = (page + 1) * (size_t)NVMTL_SWC_PAGE; return e > s->size ? s->size : e;\n",
"    const size_t lo = page * (size_t)NVMTL_SWC_PAGE;\n"
"    const size_t remaining = s->size - lo;\n"
"    return remaining < NVMTL_SWC_PAGE ? s->size : lo + NVMTL_SWC_PAGE;\n")
once("tools/test_shared_wc.c",
'    ARM("a buffer of ten and a bit pages has eleven page hashes", nvmtl_swc_init(&s, N) == 0 && s.pages == 11);\n',
'    ARM("a buffer of ten and a bit pages has eleven page hashes", nvmtl_swc_init(&s, N) == 0 && s.pages == 11);\n'
"    {\n        nvmtl_swc edge = {0};\n        edge.size = SIZE_MAX;\n        edge.pages = 1 + (SIZE_MAX - 1) / NVMTL_SWC_PAGE;\n"
'        ARM("SIZE_MAX page count is overflow-safe", edge.pages == SIZE_MAX / NVMTL_SWC_PAGE + (SIZE_MAX % NVMTL_SWC_PAGE != 0));\n'
'        ARM("SIZE_MAX final page end does not wrap", nvmtl_swc_page_end(&edge, edge.pages - 1) == SIZE_MAX);\n'
"    }\n")
print("Experimental changes applied.")
