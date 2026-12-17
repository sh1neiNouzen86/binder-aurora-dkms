/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef _BINDER_AURORA_DEPS_H
#define _BINDER_AURORA_DEPS_H

#include <linux/init.h>

#if defined(CONFIG_IPC_NS)
struct ipc_namespace;
extern struct ipc_namespace *binder_init_ipc_ns;
#endif

int __init binder_deps_init(void);

#endif /* _BINDER_AURORA_DEPS_H */
