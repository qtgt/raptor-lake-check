# raptor-lake-check

[简体中文](README.zh-CN.md)

A read-only PowerShell script for Windows that collects the signals usually associated with the Intel Core 13th/14th generation desktop processor instability issue (Vmin Shift instability): CPU model, loaded microcode revision, BIOS version, and WHEA / bugcheck events. It prints a short summary and can write a Markdown report that you can attach to a support request.

It does not change BIOS settings, voltages or clock speeds, and it cannot tell you whether a CPU is defective.

## Background

During 2024 Intel investigated reports of instability on 13th and 14th generation desktop processors: crashes in games and productivity workloads, decompression errors, and WHEA errors. Intel attributed the Vmin Shift instability to elevated operating voltage requests produced by a microcode algorithm and shipped mitigations through motherboard BIOS updates:

- June 2024: microcode 0x125, an initial mitigation for eTVB behaviour.
- August 2024: microcode 0x129, which caps voltage requests above 1.55 V, plus a two-year warranty extension for boxed 13th/14th generation processors.
- September 2024: microcode 0x12B, which rolls up the earlier fixes and addresses elevated voltage requests in idle and lightly threaded workloads.

Intel also recommends loading "Intel Default Settings" in the BIOS. This tool reports which of these signals your machine shows so that you know whether a BIOS update is still pending.

## What it checks

- CPU model, core and thread count, and whether the model is on Intel's published list of potentially affected desktop processors.
- Loaded microcode revision, read from the Windows registry (`Update Revision` under the processor device key), and how it compares with 0x125 / 0x129 / 0x12B.
- BIOS version and release date as reported through SMBIOS.
- WHEA-Logger events (IDs 17, 18, 19, 47), bugcheck events (ID 1001, WER-SystemErrorReporting) and Kernel-Power 41 events in the last N days.
- Optional watch mode: keep the script running while you stress test with y-cruncher, OCCT or a similar tool, then report how many new WHEA and bugcheck events appeared during the window.

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1 or PowerShell 7+
- No administrator rights for the default read-only report. Running elevated avoids occasional event log access errors.

## Usage

```powershell
# Default: last 30 days, console summary
powershell -ExecutionPolicy Bypass -File .\raptor-lake-check.ps1

# Wider window and a Markdown report
powershell -ExecutionPolicy Bypass -File .\raptor-lake-check.ps1 -Days 60 -ReportPath .\report.md

# Watch mode: start your stress test after the prompt, the script reports new events
powershell -ExecutionPolicy Bypass -File .\raptor-lake-check.ps1 -WatchMinutes 15

# Machine readable output
powershell -ExecutionPolicy Bypass -File .\raptor-lake-check.ps1 -Json
```

Exit code is `0` when no red flags were found and `1` when the CPU is on the affected list with an outdated microcode revision, or when WHEA / bugcheck events were found.

## Project structure

```
raptor-lake-check/
  raptor-lake-check.ps1        entry script
  lib/RaptorLakeCheck.psm1     checks, assessment and report builder
  data/affected-models.json    model list and microcode thresholds
  docs/rma-evidence.md         what to collect for a warranty request
```

## Limitations

- The microcode value comes from the loaded processor revision in the registry. It changes only after a BIOS update and a reboot. On some systems the value is missing.
- WHEA events can come from memory, storage, PCIe devices or firmware as well as from the CPU. A WHEA event is not proof of a CPU fault.
- Kernel-Power 41 only records an unclean shutdown and is not specific to this issue.
- Watch mode does not generate load; you still need your own stress test.
- The affected model list and microcode thresholds are a snapshot of Intel's September 2024 guidance stored in `data/affected-models.json`. Check Intel's current documentation before relying on the result for a warranty claim.

## License

MIT
