[Back to **README**](README.md)

# Contributing to eduBOS5

## Found something?

Open an [Issue](https://github.com/chili-chips/eduBOS5/issues). For a bug, say how to reproduce it: the bench and its `SEED`, a waveform, or a log.

## Want to change something?

1. Bigger change? Open an Issue first, so we agree on the approach.
2. Fork, branch off `main`, make the change.
3. QA:
   - **`make sanity`** in [4.sim](4.sim) passes; before the Pull Request, **`make regression`**.
   - **[run-lint](5.build/hw_build.lint/run-lint.sh)** shows no findings. Fix them at the root; waive only as the last resort, following [run-lint-waivers.txt](5.build/hw_build.lint/run-lint-waivers.txt).
   - **[run-format --check](5.build/hw_build.lint/run-format.sh)** passes. Format only through this script.
   - A mere cleanup: **[run-leq](5.build/hw_build.lint/run-leq.sh)** proves there is no functional change.
4. Open a Pull Request against `main`.
5. The maintainer ([@chili-chips](https://github.com/chili-chips), the code owner in [CODEOWNERS](.github/CODEOWNERS)) reviews it. Nothing merges without that approval.

Observe our [RTL coding rules](2.rtl/README.md#rtl-coding-rules).

## License

BSD-3-Clause ([REUSE.toml](REUSE.toml)). Your contribution takes the license of the files it goes into. A new file needs an SPDX header; `reuse lint` must pass.

## GenAI

Allowed, if:

- you understand and take responsibility for every line,
- no third-party copyrighted content gets in,
- you say in the Pull Request which tool and model you used, and for what.

Purely AI-generated work is not accepted.

-----------
#### End-of-Document
