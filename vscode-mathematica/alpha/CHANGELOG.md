# Changelog

## 1.0.0
- First release.

## 1.0.1
- Fix: .nb is opened by Mathematica by default; Mathematica α offers .nb only as an option (separate notebook type).

## 1.0.2
- The kernel's working directory is set to the notebook's folder (relative file paths work).

## 1.0.3
- Setting timingLog: append each cell's run time (ms) to a file (for benchmarking).

## 1.1.0
- Open a notebook -> the kernel starts at once and warms up graphics export (first Plot used to take ~40 s). Setting prewarm.
