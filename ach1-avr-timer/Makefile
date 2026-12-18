AVRA ?= avra
AVRDUDE ?= avrdude
PORT ?= /dev/ttyUSB0

all: main.hex

main.hex: src/main.asm
	$(AVRA) -I includes -o $@ $<

flash: main.hex
	$(AVRDUDE) -c arduino -p atmega8 -P $(PORT) -b 19200 -U flash:w:main.hex:i

# Headless run in simavr (apt install simavr libsimavr-dev)
sim/run: sim/run.c
	$(CC) -O2 -o $@ $< $(shell pkg-config --cflags --libs simavr 2>/dev/null || echo -lsimavr)

sim: main.hex sim/run
	./sim/run main.hex --ms $(MS)

# e.g. make sim-cmd MS=3000 — sends T1=2000 then RST
sim-cmd: main.hex sim/run
	./sim/run main.hex --ms $(MS) --rx "T1=2000" --rx "RST"

MS ?= 4000

clean:
	rm -f main.hex main.lst main.cof main.obj main.eep.hex src/main.obj src/main.eep.hex sim/run

.PHONY: all flash sim sim-cmd clean
