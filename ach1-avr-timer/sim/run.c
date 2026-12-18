/* simavr runner: loads main.hex on a simulated ATmega8, prints USART TX,
 * optionally injects USART RX commands after a warm-up delay.
 *
 *   ./run ../main.hex [--ms 4000] [--rx "T1=2000"] [--rx "RST"]
 *
 * Needs libsimavr-dev (or a built simavr checkout):
 *   cc -O2 -o run run.c -lsimavr
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <simavr/sim_avr.h>
#include <simavr/avr_uart.h>
#include <simavr/sim_hex.h>

static avr_t *avr;
static avr_irq_t *uart_in;

static void tx_cb(struct avr_irq_t *irq, uint32_t value, void *param) {
    (void)irq; (void)param;
    fputc((int)value, stdout);
    fflush(stdout);
}

int main(int argc, char **argv) {
    const char *hex = argc > 1 ? argv[1] : "main.hex";
    long run_ms = 4000;
    const char *rx[8];
    int rx_n = 0;

    for (int i = 2; i < argc; i++) {
        if (!strcmp(argv[i], "--ms") && i + 1 < argc) run_ms = atol(argv[++i]);
        else if (!strcmp(argv[i], "--rx") && i + 1 < argc && rx_n < 8) rx[rx_n++] = argv[++i];
    }

    ihex_chunk_p chunks = NULL;
    int nchunks = read_ihex_chunks(hex, &chunks);
    if (nchunks <= 0) {
        fprintf(stderr, "cannot read %s\n", hex);
        return 1;
    }
    avr = avr_make_mcu_by_name("atmega8");
    if (!avr) { fprintf(stderr, "no atmega8 core\n"); return 1; }
    avr_init(avr);
    avr->frequency = 16000000;
    for (int c = 0; c < nchunks; c++) {
        uint32_t base = chunks[c].baseaddr;
        if (base + chunks[c].size <= avr->flashend + 1)
            memcpy(avr->flash + base, chunks[c].data, chunks[c].size);
        else
            fprintf(stderr, "chunk %d out of flash (base %#x)\n", c, base);
    }
    free_ihex_chunks(chunks);
    avr_reset(avr);

    avr_irq_register_notify(
        avr_io_getirq(avr, AVR_IOCTL_UART_GETIRQ('0'), UART_IRQ_OUTPUT), tx_cb, NULL);
    uart_in = avr_io_getirq(avr, AVR_IOCTL_UART_GETIRQ('0'), UART_IRQ_INPUT);

    /* rx inject: 100 ms after start, ~1 byte/ms (9600 baud-like), 40 ms gap */
    avr_cycle_count_t inject_at = avr->frequency / 10;
    const avr_cycle_count_t byte_gap = avr->frequency / 1000;
    const avr_cycle_count_t inject_gap = avr->frequency / 25;
    const avr_cycle_count_t deadline = (avr_cycle_count_t)avr->frequency / 1000 * run_ms;
    int rx_i = 0, rx_c = 0;

    while (avr->cycle < deadline) {
        int state = avr_run(avr);
        if (state == cpu_Done || state == cpu_Crashed)
            break;
        if (rx_i < rx_n && avr->cycle >= inject_at) {
            const char *cmd = rx[rx_i];
            size_t len = strlen(cmd);
            if (rx_c <= (int)len) {
                uint8_t b = rx_c < (int)len ? (uint8_t)cmd[rx_c] : '\n';
                avr_raise_irq(uart_in, b);
                rx_c++;
                inject_at = avr->cycle + byte_gap;
            } else {
                fprintf(stderr, "[sent '%s' @%lums]\n", cmd,
                        (unsigned long)(avr->cycle / (avr->frequency / 1000)));
                rx_i++;
                rx_c = 0;
                inject_at = avr->cycle + inject_gap;
            }
        }
    }
    fputc('\n', stdout);
    return 0;
}
