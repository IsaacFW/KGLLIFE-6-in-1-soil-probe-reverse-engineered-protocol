# KGLLIFE 6-in-1 Soil Probe — reverse-engineered BLE protocol

Full BLE protocol documentation and a browser-based bench tool for the white-label
KGLLIFE "6-in-1 Soil Test Kit" (advertises as **`Soil_Monitoring`**, vendor app "SoilX").
No app, no cloud, no account: everything needed to read this sensor from any Web
Bluetooth-capable browser, or to implement a client on any BLE stack.

## Status

- Transport, framing, CRC, and poll command: **fully solved** (CRC verified on 100% of
  captured frames).
- Temperature and humidity scales: **exact**.
- Conductivity (EC) and illuminance: **high confidence** (within a few percent of the
  vendor app).
- Moisture and pH: channels identified, calibration incomplete — see
  [PROTOCOL.md](PROTOCOL.md) for the open questions.

## Quick start

The probe is poll-driven: write a 10-byte command to characteristic `0xFFF1`, receive one
26-byte notification on `0xFFF2`. Frame format, CRC parameters, worked examples, and the
raw→unit conversion for all eight payload fields are in [PROTOCOL.md](PROTOCOL.md).

To try it live in a browser:

```sh
./launch.sh   # serves this directory on localhost:8093 and opens Chromium
              # with Web Bluetooth enabled
```

Then **Connect** → pick `Soil_Monitoring` → **Auto-poll**. The bench page
(`index.html`, no dependencies) shows raw and converted values per field, tracks
min/max, supports state labeling for calibration runs, and exports CSV.

Web Bluetooth requires a secure context: `localhost` works as-is; a remote host needs
HTTPS. Linux desktop Chromium gates the API behind `--enable-features=WebBluetooth`
(the launcher passes it); Android Chrome has it enabled by default.

## Provenance

Reverse-engineered by observing the device's own BLE traffic (btsnoop HCI captures on
Android) and comparing live bench readings against the vendor app's displayed values.
No vendor software was decompiled and no vendor code is included. KGLLIFE and SoilX are
named only to identify the compatible hardware and app.

## License

Copyright (C) 2026 Isaac Williams.

This program is free software: you can redistribute it and/or modify it under the terms of
the GNU Affero General Public License as published by the Free Software Foundation, either
version 3 of the License, or (at your option) any later version. See [AGPL-3.0](LICENSE).

`index.html` is a network-served bench console. Under AGPL section 13, anyone who deploys a
modified copy for others to use must offer those users the corresponding source.

This work in part or full by an LLM under the supervision of Isaac Williams.
