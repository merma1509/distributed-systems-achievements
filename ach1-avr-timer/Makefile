AVRA ?= avra
AVRDUDE ?= avrdude
PORT ?= /dev/ttyUSB0

all: main.hex

main.hex: src/main.asm
	$(AVRA) -I includes -o $@ $<

flash: main.hex
	$(AVRDUDE) -c arduino -p atmega8 -P $(PORT) -b 19200 -U flash:w:main.hex:i

clean:
	rm -f main.hex main.lst main.cof main.obj main.eep.hex src/main.obj src/main.eep.hex

.PHONY: all flash clean
