# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# make qa: the checks of qa-checks.py, run by qa-kit's tier runner. Linux or WSL.
#   make qa             fast: hygiene, CI pins, RTL format, firmware lite
#   make qa QA=full     fast, then RTL lint (chip and simulation view)
#   make doctor         the tools of these checks against qa-kit/ci/pins.env
.PHONY: qa doctor
qa:
	python3 qa-kit/tier/qa.py $(or $(QA),fast)

doctor:
	python3 qa-kit/tier/qa.py doctor
