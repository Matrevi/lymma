PYTHON ?= python3
export BASE NAME TITLE SCOPE

.PHONY: help check test plan overlap ci spec sync-agents doctor dist verify-dist
help:
	@echo 'make check      仓库检查与辅助工具测试'
	@echo 'make test       仅运行辅助工具测试'
	@echo 'make plan       查看受影响的检查项，BASE 默认为 HEAD'
	@echo 'make overlap    查看本方分工和重叠路径，BASE 默认为 origin/main'
	@echo 'make ci         按变更执行检查，支持 BASE=<提交>'
	@echo 'make spec       创建规格，参数 NAME、TITLE、SCOPE'
	@echo 'make sync-agents  从 AGENTS.md 同步 CLAUDE.md'
	@echo 'make doctor     查看工具链与产品工程是否就绪'
	@echo 'make dist       从干净提交生成仓库交付包'
	@echo 'make verify-dist  对照当前提交复核交付包'
	@echo 'make docker-{config,up,ps,monitor,down,smoke}   服务联调与验收'
	@echo 'make docker-{backup,restore-check,prod-check}    快照、恢复与候选检查'

check test plan overlap ci spec sync-agents doctor dist verify-dist:
	@$(PYTHON) -m tools.repo $@

DOCKER_TASKS := config up down ps monitor smoke backup restore-check prod-check
.PHONY: $(addprefix docker-,$(DOCKER_TASKS))
$(addprefix docker-,$(DOCKER_TASKS)):
	@$(PYTHON) -m tools.containers $(patsubst docker-%,%,$@)

LAN_PYTHON ?= build/inference-tests/bin/python
export MEMBER DEVICE BUNDLE INTERFACE
LAN_COMMANDS := doctor start stop serve status member pair probe configure
.PHONY: lan-smoke $(addprefix lan-,$(LAN_COMMANDS))
$(addprefix lan-,$(LAN_COMMANDS)):
	@"$(LAN_PYTHON)" -B -m tools.lan.server $(patsubst lan-%,%,$@)

lan-smoke:
	@"$(LAN_PYTHON)" -B -m pytest -q -p no:cacheprovider services/community/test_lan.py services/sync/test_restore.py
	@"$(LAN_PYTHON)" -B -m tools.lan.contract_audit --run
