# Collecting evidence for a warranty request

Intel extended the warranty of boxed 13th/14th generation desktop processors by two years (up to five years from the original purchase date). If you want to open a request, keep the material below together. It makes the first reply from support faster.

## Before you contact support

1. Update the BIOS to the latest release from your motherboard vendor and confirm that the loaded microcode revision changed (run `raptor-lake-check.ps1` again).
2. Load Intel Default Settings in the BIOS and disable overclocking, including memory XMP/EXPO profiles, while you test.
3. Reproduce the problem with a stress test or the workload that crashes. Note the date and time of each crash.

## What to keep

- The Markdown report from `raptor-lake-check.ps1 -ReportPath report.md`, generated after the BIOS update.
- A photo or screenshot of the BIOS screen showing the microcode revision and the loaded settings.
- The purchase invoice or order record, which is used to calculate the warranty period.
- A short description of the symptoms: which application crashed, whether it was a blue screen, a freeze or a wrong calculation result.
- Exported event logs for the crash window, if support asks for them:

```powershell
wevtutil epl System %USERPROFILE%\Desktop\system-events.evtx
```

## What the report cannot do

- It does not prove that a CPU is faulty. Support will make its own determination.
- It cannot see degradation that has not produced a crash or a WHEA event yet.
- A WHEA event can come from other components. Mention any memory, storage or power changes you made so that support can rule them out.

## After a replacement

Run the script again on the replacement CPU, record the new microcode revision, and keep the same BIOS settings. A replacement does not remove the need for the updated microcode.
