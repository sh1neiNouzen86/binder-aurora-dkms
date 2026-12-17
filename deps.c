// SPDX-License-Identifier: GPL-2.0-only
/*
 * Out-of-tree symbol resolution shim for binder_linux.ko on stock linux-aurora.
 *
 * Resolves only the genuinely unexported kernel symbols referenced by the
 * Linux 7.3 Binder driver via a temporary kprobe on kallsyms_lookup_name().
 * The kprobe is unregistered immediately after obtaining kallsyms_lookup_name.
 * All resolved pointers are marked __ro_after_init and checked before use.
 */

#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/bug.h>
#include <linux/errno.h>
#include <linux/fdtable.h>
#include <linux/init.h>
#include <linux/ipc_namespace.h>
#include <linux/kprobes.h>
#include <linux/list_lru.h>
#include <linux/mm.h>
#include <linux/mmap_lock.h>
#include <linux/printk.h>
#include <linux/sched.h>
#include <linux/security.h>
#include <linux/task_work.h>
#include <linux/wait.h>

#include "deps.h"

typedef unsigned long (*kallsyms_lookup_name_t)(const char *name);

static void (*__wake_up_pollfree_ptr)(struct wait_queue_head *wq_head) __ro_after_init;
static int (*can_nice_ptr)(const struct task_struct *p, const int nice) __ro_after_init;
static struct file *(*file_close_fd_ptr)(unsigned int fd) __ro_after_init;
static bool (*list_lru_del_ptr)(struct list_lru *lru, struct list_head *item,
				int nid, struct mem_cgroup *memcg) __ro_after_init;
static int (*task_work_add_ptr)(struct task_struct *task,
				struct callback_head *twork,
				enum task_work_notify_mode mode) __ro_after_init;
static void (*zap_vma_range_ptr)(struct vm_area_struct *vma,
				 unsigned long address,
				 unsigned long size) __ro_after_init;

#ifdef CONFIG_PER_VMA_LOCK
static struct vm_area_struct *(*lock_vma_under_rcu_ptr)(struct mm_struct *mm,
							unsigned long address) __ro_after_init;
#endif

#if defined(CONFIG_IPC_NS)
struct ipc_namespace *binder_init_ipc_ns __ro_after_init;
static void (*put_ipc_ns_ptr)(struct ipc_namespace *ns) __ro_after_init;
#endif

#ifdef CONFIG_SECURITY
static int (*security_binder_set_context_mgr_ptr)(const struct cred *mgr) __ro_after_init;
static int (*security_binder_transaction_ptr)(const struct cred *from,
					      const struct cred *to) __ro_after_init;
static int (*security_binder_transfer_binder_ptr)(const struct cred *from,
						  const struct cred *to) __ro_after_init;
static int (*security_binder_transfer_file_ptr)(const struct cred *from,
						const struct cred *to,
						const struct file *file) __ro_after_init;
#endif

void __wake_up_pollfree(struct wait_queue_head *wq_head)
{
	if (unlikely(!__wake_up_pollfree_ptr)) {
		WARN_ON_ONCE(1);
		return;
	}
	__wake_up_pollfree_ptr(wq_head);
}

int can_nice(const struct task_struct *p, const int nice)
{
	if (unlikely(!can_nice_ptr)) {
		WARN_ON_ONCE(1);
		return 0;
	}
	return can_nice_ptr(p, nice);
}

struct file *file_close_fd(unsigned int fd)
{
	if (unlikely(!file_close_fd_ptr)) {
		WARN_ON_ONCE(1);
		return NULL;
	}
	return file_close_fd_ptr(fd);
}

bool list_lru_del(struct list_lru *lru, struct list_head *item, int nid,
		  struct mem_cgroup *memcg)
{
	if (unlikely(!list_lru_del_ptr)) {
		WARN_ON_ONCE(1);
		return false;
	}
	return list_lru_del_ptr(lru, item, nid, memcg);
}

int task_work_add(struct task_struct *task, struct callback_head *twork,
		  enum task_work_notify_mode mode)
{
	if (unlikely(!task_work_add_ptr)) {
		WARN_ON_ONCE(1);
		return -ESRCH;
	}
	return task_work_add_ptr(task, twork, mode);
}

void zap_vma_range(struct vm_area_struct *vma, unsigned long address,
		   unsigned long size)
{
	if (unlikely(!zap_vma_range_ptr)) {
		WARN_ON_ONCE(1);
		return;
	}
	zap_vma_range_ptr(vma, address, size);
}

#ifdef CONFIG_PER_VMA_LOCK
struct vm_area_struct *lock_vma_under_rcu(struct mm_struct *mm,
					  unsigned long address)
{
	if (unlikely(!lock_vma_under_rcu_ptr)) {
		WARN_ON_ONCE(1);
		return NULL;
	}
	return lock_vma_under_rcu_ptr(mm, address);
}
#endif

#if defined(CONFIG_IPC_NS)
void put_ipc_ns(struct ipc_namespace *ns)
{
	if (unlikely(!put_ipc_ns_ptr)) {
		WARN_ON_ONCE(1);
		return;
	}
	put_ipc_ns_ptr(ns);
}
#endif

#ifdef CONFIG_SECURITY
int security_binder_set_context_mgr(const struct cred *mgr)
{
	if (unlikely(!security_binder_set_context_mgr_ptr)) {
		WARN_ON_ONCE(1);
		return -EACCES;
	}
	return security_binder_set_context_mgr_ptr(mgr);
}

int security_binder_transaction(const struct cred *from,
				const struct cred *to)
{
	if (unlikely(!security_binder_transaction_ptr)) {
		WARN_ON_ONCE(1);
		return -EACCES;
	}
	return security_binder_transaction_ptr(from, to);
}

int security_binder_transfer_binder(const struct cred *from,
				    const struct cred *to)
{
	if (unlikely(!security_binder_transfer_binder_ptr)) {
		WARN_ON_ONCE(1);
		return -EACCES;
	}
	return security_binder_transfer_binder_ptr(from, to);
}

int security_binder_transfer_file(const struct cred *from,
				  const struct cred *to,
				  const struct file *file)
{
	if (unlikely(!security_binder_transfer_file_ptr)) {
		WARN_ON_ONCE(1);
		return -EACCES;
	}
	return security_binder_transfer_file_ptr(from, to, file);
}
#endif

static int __init binder_lookup_sym(kallsyms_lookup_name_t lookup,
				    const char *name,
				    const void *self_addr,
				    void **out)
{
	unsigned long addr;

	addr = lookup(name);
	if (!addr) {
		pr_err("failed to resolve required kernel symbol '%s'\n", name);
		return -ENOENT;
	}
	if (self_addr && addr == (unsigned long)self_addr) {
		pr_err("kernel symbol '%s' missing from vmlinux (resolved to self wrapper)\n",
		       name);
		return -ENOENT;
	}

	*out = (void *)addr;
	return 0;
}

#define RESOLVE_FN(lookup, sym) \
	binder_lookup_sym((lookup), #sym, (const void *)&sym, (void **)&sym##_ptr)

int __init binder_deps_init(void)
{
	struct kprobe kp = {
		.symbol_name = "kallsyms_lookup_name",
	};
	kallsyms_lookup_name_t lookup;
	int ret;

	ret = register_kprobe(&kp);
	if (ret < 0) {
		pr_err("register_kprobe(kallsyms_lookup_name) failed: %d\n", ret);
		return ret;
	}

	lookup = (kallsyms_lookup_name_t)kp.addr;
	unregister_kprobe(&kp);

	if (!lookup) {
		pr_err("kallsyms_lookup_name resolved to NULL\n");
		return -ENOENT;
	}

	ret = RESOLVE_FN(lookup, __wake_up_pollfree);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, can_nice);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, file_close_fd);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, list_lru_del);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, task_work_add);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, zap_vma_range);
	if (ret)
		return ret;

#ifdef CONFIG_PER_VMA_LOCK
	ret = RESOLVE_FN(lookup, lock_vma_under_rcu);
	if (ret)
		return ret;
#endif

#if defined(CONFIG_IPC_NS)
	ret = binder_lookup_sym(lookup, "init_ipc_ns", NULL,
				(void **)&binder_init_ipc_ns);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, put_ipc_ns);
	if (ret)
		return ret;
#endif

#ifdef CONFIG_SECURITY
	ret = RESOLVE_FN(lookup, security_binder_set_context_mgr);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, security_binder_transaction);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, security_binder_transfer_binder);
	if (ret)
		return ret;

	ret = RESOLVE_FN(lookup, security_binder_transfer_file);
	if (ret)
		return ret;
#endif

	return 0;
}
