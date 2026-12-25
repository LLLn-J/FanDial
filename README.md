# FanDial

A small menu bar app that controls the fans of M5 MacBook Pros.

<img src="Docs/panel.png" width="624" alt="Two FanDial panels. Light mode: both fans speeding up to a manual setting. Dark mode: both fans running faster than the setting, in orange, because the Mac is hot.">

macOS prefers quiet fans over a cool chip. During one minute of full CPU load on a 14-inch M5 Pro, it kept the
fans near 2,200 rpm, out of a possible 8,400 and 9,072, while the CPU climbed to 92 °C. FanDial lets you decide:

- **Auto**: macOS drives the fans. It switches them off while the Mac is cool, so 0 rpm is normal here.
- **Manual**: each fan holds the speed set with its slider. *Linked* moves both together.
- **Full**: both fans run at their maximum.

## Requirements

- A MacBook Pro with an M5-generation chip. Earlier Macs use different fan keys and are not supported.
- Xcode 26 or later, to build it.

Developed and tested on one Mac: a 14-inch MacBook Pro with M5 Pro on macOS 27.3.

## Install

```bash
git clone https://github.com/LLLn-J/FanDial.git
cd FanDial
./build.sh
```

Move `build/FanDial.app` to your Applications folder, open it and click **Enable fan control**. macOS asks for an
administrator password once, because only root can write fan speeds. It asks again after a rebuild, because the
helper only accepts the exact build that installed it.

## Safety

- Speeds stay within the limits the Mac reports for each fan.
- When the hottest CPU or GPU sensor averages over 100 °C, a manual speed is raised step by step, up to full
  speed at 110 °C. The panel shows this in orange.
- The fans go back to macOS when FanDial quits or crashes, when the Mac sleeps, and when the sensors stop
  responding. After sleep the chosen speed is restored.

Fixed speeds, full speed and the hand-back after a crash have been checked on real fans. The overheating boost and
the sleep handling have only been tested against simulated fans so far.

## Terminal

```bash
/Applications/FanDial.app/Contents/MacOS/FanDial status
```

`FanDial 4500` and `FanDial full` hold that speed until Ctrl-C.

## Uninstall

Quit FanDial, remove the helper, then delete the app:

```bash
sudo /Applications/FanDial.app/Contents/Resources/helper.sh uninstall
```

## How it works

Any user can read fan speeds and temperatures from the SMC, but only root can write them. So FanDial installs a
small root helper that launchd starts on demand. The helper holds a speed only while the app stays connected to it,
which is why a crash can't leave the fans stuck, and it exits when macOS is back in charge.

On M5 Macs, `F0md` and `F1md` set the mode (0 = macOS, 1 = fixed speed), and `F0Tg` and `F1Tg` set the target in
rpm. Earlier Apple silicon uses `F0Md` instead, and M3 and M4 also need an unlock step.

| Path | Contents |
| --- | --- |
| `Sources/CSMC` | AppleSMC calls in C |
| `Sources/FanCore` | SMC keys, sensors, and the rules for who drives the fans |
| `Sources/fandiald` | Root helper, the only part that writes to the SMC |
| `Sources/FanDial` | Menu bar app and Terminal commands |

Run the tests with `swift test`.

## Credits

[fanset](https://github.com/maroffo/fanset) and [MacFanControl](https://github.com/raminsharifi/MacFanControl)
document how the fan keys behave on M5.

## License

[MIT](LICENSE)
