#
# SPDX-License-Identifier:	GPL-2.0+
#

dtb-$(CONFIG_ARCH_ROCKCHIP) += qingyudd01.dtb

targets += $(dtb-y)

PHONY += dtbs
dtbs: $(addprefix $(obj)/, $(dtb-y))
	@:

clean-files := *.dtb
