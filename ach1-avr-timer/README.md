# Parallel timers on ATmega8 (AVR assembler)

Two CTC timers ticking at 1 ms each. Timer 1 prints `TIMER1_STR` ("ping"),
timer 2 prints `TIMER2_STR` ("pong") to USART @ 9600. Strings and
intervals live in SRAM and can be changed at runtime.

## Commands over USART

Line ends with `\n`, answers are `OK` / `ERR`.

```
T1=<ms>      set timer1 interval
T2=<ms>      set timer2 interval
STR1=<text>  set timer1 string (<= 32 bytes)
STR2=<text>  set timer2 string
RST          restart both timers
```

Before applying a new interval or string the firmware checks
`interval * 9600 >= len * 10000` (interval must cover the string's
transmission time) and replies `ERR` if not. Timers keep running
during the check — parameters are swapped in a short cli section.

## Minimum interval sum (level 2)

A byte costs 10 bits at 9600 baud = ~1.042 ms. `ping\r\n` is 6 bytes
= 6.25 ms, same for `pong\r\n`. Each timer is only correct while its
interval >= its string's TX time, so the minimal workable sum is
**12.5 ms** (use >= 13 ms in practice for queue headroom).

Output timing: compare-match period is hardware-exact; the only jitter
is the ISR prologue (~50 cycles = ~3 µs at 16 MHz, less than one /64
timer tick = 4 µs), and it doesn't accumulate.

## Build

```
avra -I includes -o main.hex src/main.asm   # or: make
make flash PORT=/dev/ttyUSB0                # avrdude, arduino bootloader
```

`F_CPU` in `src/main.asm` is 16 MHz — change it for internal RC (1 MHz)
and rebuild; UBRR and the tick rate follow automatically.

## Simulating

`sim/run.c` is a small simavr harness — prints USART output and can
feed RX commands at 9600-baud pace. On Linux:

```
sudo apt install simavr libsimavr-dev
make sim MS=5000                                  # watch ping/pong
make sim-cmd                                      # sends T1=2000, RST
./sim/run main.hex --ms 6000 --rx "STR1=beep"     # custom commands
```

Layout: `src/main.asm` — firmware, `includes/m8def.inc` — ATmega8
register definitions.
