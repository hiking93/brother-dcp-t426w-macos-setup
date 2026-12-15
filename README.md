# Brother DCP-T426W on macOS

Brother ships no macOS printer driver for the DCP-T426W, and the printer does not support
AirPrint. This script adds it as a regular macOS printer, so it appears in the system print
dialog. It installs no vendor software.

## Install

The Mac and the printer must be on the same network.

```sh
./install.sh
```

The script finds the printer with Bonjour and adds a queue named `Brother_DCP_T426W`.
If Bonjour does not find the printer, pass its hostname or IP address.

```sh
./install.sh 192.0.2.10
```

To remove the queue, run `./install.sh --uninstall`.

## Print options

| Option | Values |
| --- | --- |
| Paper size | A4, A5, A6, B5, B6, Letter, Executive, 3.5x5, 4x6, 5x7, 5x8, envelopes, custom |
| Borderless | A4, A6, Letter, 3.5x5, 4x6, 5x7, 5x8 |
| Media type | Plain, inkjet paper, glossy photo, Brother BP71 |
| Color | Color, grayscale |
| Quality | Draft at 300 dpi, Normal and High at 600 dpi |

The same options work from the command line.

```sh
lp -d Brother_DCP_T426W file.pdf
lp -d Brother_DCP_T426W -o ColorModel=Gray -o cupsPrintQuality=Draft file.pdf
```

## How it works

The macOS "Add Printer" dialog needs AirPrint, which uses the `image/urf` format. The
DCP-T426W does not accept that format, so the dialog finds no driver.

The printer does accept `image/pwg-raster` over IPP. That is the IPP Everywhere standard,
and CUPS on macOS supports it with built-in filters.

```
app -> PDF -> cgpdftoraster -> rastertopwg -> ipp://HOST:631/ipp/print
```

`ppd/Brother_DCP_T426W.ppd` lists the printer's paper sizes, margins and resolutions.
CUPS generated it from the attributes the printer reports over IPP. To generate it again
from your own printer, run `./install.sh --regenerate`.
