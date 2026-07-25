# KGLLIFE 6-in-1 Soil Probe — BLE Protocol & Field Map

Reverse-engineered from btsnoop HCI captures (Android) + live Web Bluetooth bench
(`index.html`) + calibration against the SoilX vendor app's displayed values. Everything
needed to read this sensor from a browser — or any BLE stack — is here.

Status: **transport, framing, CRC, and poll command fully solved.** 4 of 6 sensor fields
have confirmed unit scales (temperature and humidity are exact). 2 fields (moisture, pH) are
identified but under-calibrated.

---

## Device identity

- Advertised name: **`Soil_Monitoring`**
- The vendor app shows the device's serial as the MAC without separators
  (MAC `aa:bb:cc:dd:ee:ff` → `SN aabbccddeeff`).
- White-label KGLLIFE "6-in-1 Soil Test Kit"; vendor app = "SoilX".
- **Poll-driven, not streaming.** It emits nothing on its own. The host writes a poll
  command; the probe answers with exactly one notification. Passive BLE sniffing shows
  silence — you must send the command. (This is why nRF Connect "just listening" sees
  nothing.)
- One BLE central at a time. If the SoilX app is connected, the probe won't advertise /
  accept another connection. Force-close it first.

## GATT interface

| Role | Service | Characteristic | Value handle | Properties |
|---|---|---|---|---|
| Poll command (write) | `0xFFF0` | `0xFFF1` | `0x000A` | Write / Write-No-Resp |
| Readings (notify) | `0xFFF0` | `0xFFF2` | `0x000C` | Notify (enable CCCD `0x000D` ← `0x0100`) |

There is a second vendor service `0xAE00` (chars `0xAE01` write / `0xAE02` notify, CCCD
`0x0085`) that the app touches but never uses for sensor data — likely OTA/config. Ignore it.

Standard GATT handles for reference: `0x0003` = Device Name (`"Soil_Monitoring"`),
`0x0006` = Service Changed.

## Frame format

Both directions share one framing:

```
68 79 | LL LL | TT | SS | ...payload... | CC CC | 0D 0A
"hy"    length  type seq                  CRC     CRLF
```

- **Magic**: `0x68 0x79` (ASCII "hy").
- **Length** `LL LL`: big-endian, = frame length **excluding** the trailing CRLF
  (i.e. total bytes − 2). Poll = `0x0008` (10 total), reply = `0x0018` = 24 (26 total).
- **Type** `TT`: `0x01` = command (host→probe), `0x81` = reply (probe→host).
- **Seq** `SS`: 1-byte sequence, 1..255, echoed in the reply. Vendor app increments each poll.
- **CRC** `CC CC`: **CRC-16/CCITT-FALSE** — poly `0x1021`, init `0xFFFF`, no input/output
  reflection, no final XOR — stored **big-endian**, computed over every byte from the magic
  up to (not including) the CRC. Verified on 100% of captured frames.
- **CRLF**: `0x0D 0x0A`.

### Poll command (host → probe, char 0xFFF1)

10 bytes: `68 79 00 08 01 <seq> <crc-hi> <crc-lo> 0d 0a`

Worked examples (crc over `68 79 00 08 01 <seq>`):

| seq | full frame |
|----|----|
| 01 | `68 79 00 08 01 01 63 01 0d 0a` |
| 02 | `68 79 00 08 01 02 53 62 0d 0a` |
| 03 | `68 79 00 08 01 03 43 43 0d 0a` |

JS to build one (from `index.html`):

```js
function crc16(bytes) {              // CRC-16/CCITT-FALSE
  let c = 0xFFFF;
  for (const b of bytes) { c ^= b << 8;
    for (let i = 0; i < 8; i++) c = (c & 0x8000) ? ((c << 1) ^ 0x1021) & 0xFFFF : (c << 1) & 0xFFFF; }
  return c;
}
function pollFrame(seq) {
  const d = [0x68, 0x79, 0x00, 0x08, 0x01, seq];
  const c = crc16(d);
  return new Uint8Array([...d, c >> 8, c & 0xFF, 0x0d, 0x0a]);
}
```

### Reply (probe → host, notify char 0xFFF2)

26 bytes. After the 6-byte header (`68 79 00 18 81 <seq>`) come **8 × uint16 big-endian**
payload fields, then CRC + CRLF:

```
68 79 00 18 81 SS  f0hi f0lo f1hi f1lo f2hi f2lo f3hi f3lo
               f4hi f4lo f5hi f5lo f6hi f6lo f7hi f7lo  CChi CClo 0D 0A
```

Payload fields are at byte offsets 6..21 (f_i = bytes `6+2i`, `7+2i`).

## Field map (the important part)

Confirmed by matching bench readings against SoilX app values. The **air** state (the
only fully thermally-settled one) matched the app *exactly*, so scales anchored there are
trustworthy; transient states drift because temperature is slow and the app's on-screen value
lags its own sync by up to a minute ("wait 1 minute before checking" — the app says so).

| Field | Meaning | Conversion | Confidence | Notes |
|---|---|---|---|---|
| **f0** | pH | ~narrow raw band, needs calibration | **low** | 86–91 raw across all states; poor resolution out of calibrated soil |
| **f1** | **Humidity %** | `% = f1 / 10` | **exact** | air 524 → 52.4 % vs app 52.4 % |
| **f2** | **Temperature** | `°C = f2 / 10` ( `°F = f2·0.18 + 32` ) | **exact** | air 216 → 21.6 °C → 70.9 °F vs app 71.1 °F; fridge run gave a clean cooling curve |
| f3 | unused | — | — | always 0 |
| **f4** | **Conductivity (EC)** | `µS/cm ≈ f4` (×0.98) | **high** | 0 out of soil; water 1490→1512, wet soil 2151→2052 |
| **f5** | Moisture (raw) | high ≈ dry, low ≈ wet | medium | ~17900 in air/hand/**water**, only drops (13152) in genuinely saturated soil — ignores ion-free water |
| f6 | unused | — | — | always 0 |
| **f7** | **Illuminance** | `lux ≈ f7` (×1.05) | **high** | air 11→10, hand 41→35, wet soil 5143→5350 |

### The moisture / conductivity knot (unresolved)

The app shows **both** "Moisture %" and "Conductivity", but both respond to the same physical
thing — *wetness carrying dissolved ions*. The app's **Moisture %** is a **saturating
transform of f4** (rises fast, caps ~96 %): water f4 1490 → 96 %, wet soil 2151 → 96 %, dry
soil 440 → 65 %. Meanwhile **f5** stays high (dry-looking) even in plain water and only drops
in saturated soil, so it may be a truer "soil is soaked" channel that ignores ion-free water.

For potting mix (always has nutrients/salts) **both f4 and f5 track how wet a pot is**, so
either works as a watering signal. To split moisture from salinity cleanly, capture one more
run in the **same** soil at `dry → damp → soaked` (salinity constant, only moisture varies).
Not yet done — contributions welcome.

### pH (unresolved)

f0 sits in a narrow 86–91 band with almost no resolution across states. pH electrodes need
stable, calibrated soil contact; none of the captured states (air/hand/water/loose soil)
provide it. Treat f0 as "the pH channel" but don't trust a derived value without proper
2-point buffer calibration (pH 4.0 / 7.0 reference solutions).

## Calibration dataset (for reference)

Per-state averaged raw fields (bench) vs SoilX app display. States labeled on the bench page;
app values timestamped by the app's "Updated At".

| State | f0 | f1 | f2 | f4 | f5 | f7 | app Hum | app Temp | app Cond | app pH | app Moist | app Lux |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| air | 91 | 524 | 216 | 0 | 17920 | 11 | 52.4 % | 71.1 °F | 0 | 7.0 | 0 % | 10 |
| hand | 87 | 522 | 234 | 0 | 17937 | 41 | 52.1 % | 82.4 °F | 13 | 6.4 | 19 % | 35 |
| water | 87 | 517 | 219 | 1490 | 17504 | 32 | 52.2 % | 79.2 °F | 1512 | 6.8 | 96 % | 32 |
| dry soil | 86 | 554 | 248 | 440 | 17824 | 796 | 58.4 % | 84.9 °F | 631 | 5.8 | 65 % | 346 |
| wet soil | 86 | 620 | 336 | 2151 | 13152 | 5143 | 61.0 % | 87.1 °F | 2052 | 5.5 | 96 % | 5350 |

Fridge run (probe warm → cold, ~57 s, not settled): f2 fell 216→95 (temperature cooling
curve), f1 fell 524→482 (humidity), f7 held 0 (dark), f5 held 17920 (dry). This is what
confirmed f2 = temperature and f1 = humidity independently of the app.

---

## Bench tool usage

- `./launch.sh` — serves this dir on <http://localhost:8093> and opens a dedicated Chromium
  profile with Web Bluetooth enabled (`--enable-features=WebBluetooth`; Linux Chromium gates
  it) and a local debug port on 9222.
- In the page: **Connect** → pick `Soil_Monitoring` (tick "show all devices" if the filtered
  list is empty — Linux BlueZ cache quirk) → **Auto-poll**. Set a **state label** before each
  condition; **Export CSV** dumps everything.
- **Reading samples without the Export button**: the page keeps all samples in memory. Attach
  over the debug port and pull them:
  ```js
  import puppeteer from "puppeteer-core";
  const b = await puppeteer.connect({ browserURL: "http://127.0.0.1:9222", defaultViewport: null });
  const p = (await b.pages()).find(x => x.url().includes("8093"));
  console.log(JSON.stringify(await p.evaluate(() =>
    samples.map(s => ({ t: s.t.toISOString(), label: s.label, seq: s.seq, f: s.fields })))));
  b.disconnect();
  ```
- Gotcha: the page's auto-poll stops on the **first** failed BLE write. A resilient loop can
  be injected over CDP (swallow transient write errors, keep the interval alive) without
  reloading (reload drops the BLE link and clears samples).

## Platform notes

- **Web Bluetooth = BLE only**, and needs a **secure context**. `localhost` counts (bench).
  On a phone it needs HTTPS. Desktop Linux Chromium needs `--enable-features=WebBluetooth`;
  Android Chrome has it on by default.
- A **fridge is a Faraday cage** — BLE may drop when the door shuts. It survived here, but
  don't rely on it; pull-and-read-immediately works too (temperature lags on thermal mass).
