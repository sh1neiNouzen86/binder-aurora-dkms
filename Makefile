# SPDX-License-Identifier: GPL-2.0-only
KVER ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KVER)/build
PWD  := $(shell pwd)
LLVM ?= 1

all: modules

modules:
	$(MAKE) -C $(KDIR) M=$(PWD) LLVM=$(LLVM) modules

modules_install:
	$(MAKE) -C $(KDIR) M=$(PWD) LLVM=$(LLVM) modules_install

clean:
	$(MAKE) -C $(KDIR) M=$(PWD) LLVM=$(LLVM) clean

.PHONY: all modules modules_install clean
