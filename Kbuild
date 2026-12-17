# SPDX-License-Identifier: GPL-2.0-only
ccflags-y += -I$(src) \
	-DCONFIG_ANDROID_BINDER_IPC=1 \
	-DCONFIG_ANDROID_BINDERFS=1 \
	-DCONFIG_ANDROID_BINDER_DEVICES='"binder,hwbinder,vndbinder"'

obj-m := binder_linux.o
binder_linux-y := deps.o binder.o binder_alloc.o binderfs.o binder_netlink.o
