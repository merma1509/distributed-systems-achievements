; =====================================================================
; Achievement #1 — «Параллельный» таймер (AVR Assembler, ATmega8)
; =====================================================================
; Два параллельных таймера. При срабатывании Timer1 в USART выводится
; TIMER1_STR ("ping\r\n"), при срабатывании Timer2 — TIMER2_STR
; ("pong\r\n").
;
; Уровни сложности реализованы в одном коде:
;   1. Базовый   — два таймера, интервалы константами TIMERx_INTERVAL.
;   2. Средний   — точность вывода (см. анализ в README), минимальная
;                  допустимая сумма интервалов вычислена и проверяется.
;   3. Высокий   — система команд через USART (изменение интервалов,
;                  строк, перезапуск), проверка осуществимости, таймеры
;                  на время вычислений не останавливаются.
;
; Архитектура:
;   Timer1 CTC /64 -> 1 мс база, ISR отсчитывает TIMER1_INTERVAL мс
;   Timer2 CTC /64 -> 1 мс база, ISR отсчитывает TIMER2_INTERVAL мс
;   USART TX — кольцевой буфер + прерывание UDRE (таймеры не блокируются)
;   USART RX — построчный приём команд в отдельный буфер
;
; Ассемблер: avra (.include "m8def.inc")
; =====================================================================

.nolist
.include "m8def.inc"
.list

; ------------------------- Конфигурация ------------------------------
.equ    F_CPU            = 16000000
.equ    BAUD             = 9600
.equ    UBRR_VAL         = F_CPU/(16*BAUD)-1

.equ    TIMER1_INTERVAL  = 1000           ; мс, начальное значение
.equ    TIMER2_INTERVAL  = 1500           ; мс, начальное значение

.equ    STR_MAX          = 32             ; макс. длина строки в байтах
.equ    TXBUF_LEN        = 128            ; кольцевой буфер TX (степень 2)
.equ    RXBUF_LEN        = 64             ; приёмная строка команды

; ------------------------- Регистры ----------------------------------
.def    tmp     = r16
.def    tmp2    = r17
.def    tmp3    = r18
.def    tmp4    = r19
.def    sreg_sav= r20
.def    arg     = r21                     ; байт для tx_push
; r24:r25 — счётчики/параметры внутри ISR и арифметики
; r26:r27 X, r28:r29 Y, r30:r31 Z

; mul16: op1 r17:r16, op2 r19:r18 -> res r23:r22:r21:r20
.def    m16rL   = r16
.def    m16rH   = r17
.def    m16sL   = r18
.def    m16sH   = r19
.def    mres0   = r20
.def    mres1   = r21
.def    mres2   = r22
.def    mres3   = r23


; ------------------------- Память ------------------------------------
.dseg
.org    SRAM_START                        ; иначе метки попадают на регистры/I/O
t1_interval:    .byte 2                   ; мс, период Timer1
t2_interval:    .byte 2                   ; мс, период Timer2
t1_cnt:         .byte 2                   ; остаток мс до срабатывания
t2_cnt:         .byte 2
str1_len:       .byte 1
str2_len:       .byte 1
str1_buf:       .byte STR_MAX
str2_buf:       .byte STR_MAX
tx_head:        .byte 1
tx_tail:        .byte 1
tx_buf:         .byte TXBUF_LEN
rx_pos:         .byte 1
line_flag:      .byte 1                   ; 1 = line_buf занята строкой
rx_buf:         .byte RXBUF_LEN
line_buf:       .byte RXBUF_LEN

; ------------------------- Векторы прерываний ------------------------
.cseg
.org    0x0000
        rjmp    RESET
.org    OC2addr
        rjmp    TIMER2_ISR
.org    OC1Aaddr
        rjmp    TIMER1_ISR
.org    URXCaddr
        rjmp    RXC_ISR
.org    UDREaddr
        rjmp    UDRE_ISR

; =====================================================================
; Инициализация
; =====================================================================
RESET:
        ldi     tmp, high(RAMEND)
        out     SPH, tmp
        ldi     tmp, low(RAMEND)
        out     SPL, tmp

        ; --- USART: 9600 8N1, RX+TX, прерывание приёма ---
        ldi     tmp, high(UBRR_VAL)
        out     UBRRH, tmp
        ldi     tmp, low(UBRR_VAL)
        out     UBRRL, tmp
        ldi     tmp, (1<<RXEN)|(1<<TXEN)|(1<<RXCIE)
        out     UCSRB, tmp
        ldi     tmp, (1<<URSEL)|(1<<UCSZ1)|(1<<UCSZ0)
        out     UCSRC, tmp

        ; --- Переменные ---
        clr     tmp
        sts     tx_head, tmp
        sts     tx_tail, tmp
        sts     rx_pos, tmp
        sts     line_flag, tmp

        ldi     tmp, high(TIMER1_INTERVAL)
        sts     t1_interval+1, tmp
        sts     t1_cnt+1, tmp
        ldi     tmp, low(TIMER1_INTERVAL)
        sts     t1_interval, tmp
        sts     t1_cnt, tmp

        ldi     tmp, high(TIMER2_INTERVAL)
        sts     t2_interval+1, tmp
        sts     t2_cnt+1, tmp
        ldi     tmp, low(TIMER2_INTERVAL)
        sts     t2_interval, tmp
        sts     t2_cnt, tmp

        ; --- Строки по умолчанию: "ping\r\n" / "pong\r\n" ---
        ldi     ZL, low(str1_buf)
        ldi     ZH, high(str1_buf)
        ldi     tmp, 'p'
        st      Z+, tmp
        ldi     tmp, 'i'
        st      Z+, tmp
        ldi     tmp, 'n'
        st      Z+, tmp
        ldi     tmp, 'g'
        st      Z+, tmp
        ldi     tmp, 0x0D
        st      Z+, tmp
        ldi     tmp, 0x0A
        st      Z+, tmp
        ldi     tmp, 6
        sts     str1_len, tmp

        ldi     ZL, low(str2_buf)
        ldi     ZH, high(str2_buf)
        ldi     tmp, 'p'
        st      Z+, tmp
        ldi     tmp, 'o'
        st      Z+, tmp
        ldi     tmp, 'n'
        st      Z+, tmp
        ldi     tmp, 'g'
        st      Z+, tmp
        ldi     tmp, 0x0D
        st      Z+, tmp
        ldi     tmp, 0x0A
        st      Z+, tmp
        ldi     tmp, 6
        sts     str2_len, tmp

        ; --- Timer1: CTC, /64, OCR1A=249 -> совпадение каждые 1 мс ---
        clr     tmp
        out     TCCR1A, tmp
        ldi     tmp, (1<<WGM12)|(1<<CS11)|(1<<CS10)
        out     TCCR1B, tmp
        clr     tmp
        out     OCR1AH, tmp
        ldi     tmp, 249
        out     OCR1AL, tmp

        ; --- Timer2: CTC, /64, OCR2=249 -> совпадение каждые 1 мс ---
        ldi     tmp, (1<<WGM21)|(1<<CS22)
        out     TCCR2, tmp
        ldi     tmp, 249
        out     OCR2, tmp

        ldi     tmp, (1<<OCIE1A)|(1<<OCIE2)
        out     TIMSK, tmp

        sei

; =====================================================================
; Главный цикл — разбор команд (уровень 3)
; =====================================================================
MAIN_LOOP:
        lds     tmp, line_flag
        tst     tmp
        breq    MAIN_LOOP
        rcall   handle_command
        clr     tmp
        sts     line_flag, tmp
        rjmp    MAIN_LOOP

; =====================================================================
; Timer1 compare ISR — 1 мс тик, по нулям -> вывести str1
; =====================================================================
TIMER1_ISR:
        push    tmp
        in      sreg_sav, SREG
        push    tmp2
        push    tmp3
        push    tmp4
        push    ZL
        push    ZH
        push    arg
        push    r22
        push    XL
        push    XH
        lds     tmp, t1_cnt
        lds     tmp2, t1_cnt+1
        subi    tmp, 1
        sbci    tmp2, 0
        sts     t1_cnt, tmp
        sts     t1_cnt+1, tmp2
        or      tmp, tmp2
        brne    T1_DONE
        ; перезарядка счётчика
        lds     tmp, t1_interval
        lds     tmp2, t1_interval+1
        sts     t1_cnt, tmp
        sts     t1_cnt+1, tmp2
        ; enqueue строки
        ldi     XL, low(str1_buf)
        ldi     XH, high(str1_buf)
        lds     r22, str1_len
T1_PUSH:
        ld      arg, X+
        rcall   tx_push
        dec     r22
        brne    T1_PUSH
T1_DONE:
        pop     XH
        pop     XL
        pop     r22
        pop     arg
        pop     ZH
        pop     ZL
        pop     tmp4
        pop     tmp3
        pop     tmp2
        out     SREG, sreg_sav
        pop     tmp
        reti

; =====================================================================
; Timer2 compare ISR — то же для str2
; =====================================================================
TIMER2_ISR:
        push    tmp
        in      sreg_sav, SREG
        push    tmp2
        push    tmp3
        push    tmp4
        push    ZL
        push    ZH
        push    arg
        push    r22
        push    XL
        push    XH
        lds     tmp, t2_cnt
        lds     tmp2, t2_cnt+1
        subi    tmp, 1
        sbci    tmp2, 0
        sts     t2_cnt, tmp
        sts     t2_cnt+1, tmp2
        or      tmp, tmp2
        brne    T2_DONE
        lds     tmp, t2_interval
        lds     tmp2, t2_interval+1
        sts     t2_cnt, tmp
        sts     t2_cnt+1, tmp2
        ldi     XL, low(str2_buf)
        ldi     XH, high(str2_buf)
        lds     r22, str2_len
T2_PUSH:
        ld      arg, X+
        rcall   tx_push
        dec     r22
        brne    T2_PUSH
T2_DONE:
        pop     XH
        pop     XL
        pop     r22
        pop     arg
        pop     ZH
        pop     ZL
        pop     tmp4
        pop     tmp3
        pop     tmp2
        out     SREG, sreg_sav
        pop     tmp
        reti

; =====================================================================
; tx_push — положить байт arg в кольцевой буфер TX.
; Безопасна из ISR и main (сохраняет/восстанавливает SREG, cli-секция).
; При переполнении байт отбрасывается.
; =====================================================================
tx_push:
        in      tmp2, SREG
        cli
        ; kick: если передатчик свободен и очередь не пуста — выдать байт
        lds     tmp3, tx_head
        lds     tmp4, tx_tail
        cp      tmp3, tmp4
        breq    TXP_INS                   ; очередь пуста — кикать нечего
        sbis    UCSRA, UDRE
        rjmp    TXP_INS                   ; передатчик занят — ждёт UDRE ISR
        ldi     ZL, low(tx_buf)
        ldi     ZH, high(tx_buf)
        add     ZL, tmp4
        clr     tmp3
        adc     ZH, tmp3
        ld      tmp3, Z
        out     UDR, tmp3                 ; buf[tail] -> UDR
        inc     tmp4
        andi    tmp4, TXBUF_LEN-1
        sts     tx_tail, tmp4
TXP_INS:
        ; вставить arg: короткий путь — очередь пуста и передатчик свободен
        lds     tmp3, tx_head
        lds     tmp4, tx_tail
        cp      tmp3, tmp4
        brne    TXP_QUE
        sbis    UCSRA, UDRE
        rjmp    TXP_QUE
        out     UDR, arg                  ; сразу в UDR, без буфера
        rjmp    TXP_UDRIE
TXP_QUE:
        inc     tmp3
        andi    tmp3, TXBUF_LEN-1
        cp      tmp3, tmp4
        breq    TXP_OUT                   ; буфер полон — отбросить
        lds     tmp3, tx_head
        ldi     ZL, low(tx_buf)
        ldi     ZH, high(tx_buf)
        add     ZL, tmp3
        clr     tmp4
        adc     ZH, tmp4                  ; Z = tx_buf + head
        st      Z, arg
        inc     tmp3
        andi    tmp3, TXBUF_LEN-1
        sts     tx_head, tmp3
TXP_UDRIE:
        in      tmp3, UCSRB
        ori     tmp3, (1<<UDRIE)          ; включить прерывание UDRE
        out     UCSRB, tmp3
TXP_OUT:
        out     SREG, tmp2
        ret

; =====================================================================
; UDRE ISR — выдать следующий байт из буфера
; =====================================================================
UDRE_ISR:
        push    tmp
        in      sreg_sav, SREG
        push    ZL
        push    ZH
        push    tmp2
        lds     tmp, tx_tail
        lds     tmp2, tx_head
        cp      tmp, tmp2
        brne    UDRE_SEND
        in      tmp, UCSRB                ; буфер пуст — выкл. UDRIE
        andi    tmp, ~(1<<UDRIE)
        out     UCSRB, tmp
        rjmp    UDRE_DONE
UDRE_SEND:
        ldi     ZL, low(tx_buf)
        ldi     ZH, high(tx_buf)
        add     ZL, tmp
        clr     tmp2
        adc     ZH, tmp2
        ld      tmp2, Z
        out     UDR, tmp2
        inc     tmp
        andi    tmp, TXBUF_LEN-1
        sts     tx_tail, tmp
UDRE_DONE:
        pop     tmp2
        pop     ZH
        pop     ZL
        out     SREG, sreg_sav
        pop     tmp
        reti

; =====================================================================
; RXC ISR — посимвольный приём строки команды.
; По '\n' строка копируется в line_buf, ставится line_flag.
; =====================================================================
RXC_ISR:
        push    tmp
        in      sreg_sav, SREG
        push    tmp2
        push    tmp3
        push    ZL
        push    ZH
        in      tmp, UDR                  ; принятый байт
        cpi     tmp, 0x0D
        breq    RXC_DONE                  ; '\r' игнорируем
        cpi     tmp, 0x0A
        breq    RXC_EOL
        ; обычный символ -> rx_buf
        lds     tmp2, rx_pos
        cpi     tmp2, RXBUF_LEN-1
        brsh    RXC_DONE                  ; переполнение — игнор
        ldi     ZL, low(rx_buf)
        ldi     ZH, high(rx_buf)
        add     ZL, tmp2
        clr     tmp3
        adc     ZH, tmp3
        st      Z, tmp
        inc     tmp2
        sts     rx_pos, tmp2
        rjmp    RXC_DONE
RXC_EOL:
        ; если line_buf свободна — копируем строку
        lds     tmp2, line_flag
        tst     tmp2
        brne    RXC_CLEAR                 ; занята — строка теряется
        ldi     ZL, low(rx_buf)
        ldi     ZH, high(rx_buf)
        ldi     XL, low(line_buf)
        ldi     XH, high(line_buf)
        lds     tmp3, rx_pos
        tst     tmp3
        breq    RXC_CLEAR                 ; пустая строка — не нужна
RXC_COPY:
        ld      tmp, Z+
        st      X+, tmp
        dec     tmp3
        brne    RXC_COPY
        clr     tmp
        st      X, tmp                    ; завершающий 0
        ldi     tmp, 1
        sts     line_flag, tmp
RXC_CLEAR:
        clr     tmp
        sts     rx_pos, tmp
RXC_DONE:
        pop     ZH
        pop     ZL
        pop     tmp3
        pop     tmp2
        out     SREG, sreg_sav
        pop     tmp
        reti

; =====================================================================
; Уровень 3 — система команд
;   T1=<ms>    интервал таймера 1
;   T2=<ms>    интервал таймера 2
;   STR1=<txt> строка таймера 1 (без CRLF, добавляется автоматически? нет — as is)
;   STR2=<txt> строка таймера 2
;   RST        перезапуск обоих таймеров
; Ответ: "OK\r\n" или "ERR\r\n"
; =====================================================================
handle_command:
        push    tmp
        push    tmp2
        push    tmp3
        push    tmp4
        push    ZL
        push    ZH
        push    XL
        push    XH

        ldi     ZL, low(line_buf)
        ldi     ZH, high(line_buf)

        ; --- "RST" ---
        ld      tmp, Z+
        cpi     tmp, 'R'
        brne    HC_T1
        ld      tmp, Z+
        cpi     tmp, 'S'
        breq    PC+2
        rjmp    HC_ERR
        ld      tmp, Z+
        cpi     tmp, 'T'
        breq    PC+2
        rjmp    HC_ERR
        ld      tmp, Z
        tst     tmp
        breq    PC+2
        rjmp    HC_ERR
        ; перезапуск: перезарядить счётчики (cli-секция, таймеры идут)
        in      tmp2, SREG
        cli
        lds     tmp, t1_interval
        lds     tmp3, t1_interval+1
        sts     t1_cnt, tmp
        sts     t1_cnt+1, tmp3
        lds     tmp, t2_interval
        lds     tmp3, t2_interval+1
        sts     t2_cnt, tmp
        sts     t2_cnt+1, tmp3
        out     SREG, tmp2
        rjmp    HC_OK

HC_T1:  ; --- "T1=<num>" ---
        cpi     tmp, 'T'
        breq    PC+2
        rjmp    HC_STR
        ld      tmp, Z+
        cpi     tmp, '1'
        breq    HC_T1N
        cpi     tmp, '2'
        breq    PC+2
        rjmp    HC_ERR
        rjmp    HC_T2N
HC_T1N:
        ld      tmp, Z+
        cpi     tmp, '='
        breq    PC+2
        rjmp    HC_ERR
        rcall   parse_num                 ; r25:r24 = значение, tmp=флаг
        tst     tmp
        brne    PC+2
        rjmp    HC_ERR
        ; feasibility: t1_interval*BAUD >= str1_len*10000
        lds     tmp2, str1_len
        rcall   feasible
        tst     tmp
        brne    PC+2
        rjmp    HC_ERR
        in      tmp2, SREG
        cli
        sts     t1_interval, r24
        sts     t1_interval+1, r25
        sts     t1_cnt, r24
        sts     t1_cnt+1, r25
        out     SREG, tmp2
        rjmp    HC_OK
HC_T2N:
        ld      tmp, Z+
        cpi     tmp, '='
        breq    PC+2
        rjmp    HC_ERR
        rcall   parse_num
        tst     tmp
        brne    PC+2
        rjmp    HC_ERR
        lds     tmp2, str2_len
        rcall   feasible
        tst     tmp
        brne    PC+2
        rjmp    HC_ERR
        in      tmp2, SREG
        cli
        sts     t2_interval, r24
        sts     t2_interval+1, r25
        sts     t2_cnt, r24
        sts     t2_cnt+1, r25
        out     SREG, tmp2
        rjmp    HC_OK

HC_STR: ; --- "STR1=<txt>" / "STR2=<txt>" ---
        cpi     tmp, 'S'
        breq    PC+2
        rjmp    HC_ERR
        ld      tmp, Z+
        cpi     tmp, 'T'
        breq    PC+2
        rjmp    HC_ERR
        ld      tmp, Z+
        cpi     tmp, 'R'
        breq    PC+2
        rjmp    HC_ERR
        ld      tmp, Z+
        cpi     tmp, '1'
        breq    HC_S1
        cpi     tmp, '2'
        breq    PC+2
        rjmp    HC_ERR
        rjmp    HC_S2
HC_S1:
        ld      tmp, Z+
        cpi     tmp, '='
        breq    PC+2
        rjmp    HC_ERR
        ; скопировать строку во временный буфер = обратно в rx_buf (свободен)
        ldi     XL, low(rx_buf)
        ldi     XH, high(rx_buf)
        clr     tmp3                      ; длина
HC_S1C:
        ld      tmp, Z+
        tst     tmp
        breq    HC_S1E
        cpi     tmp3, STR_MAX
        brlo    PC+2
        rjmp    HC_ERR                    ; слишком длинная
        st      X+, tmp
        inc     tmp3
        rjmp    HC_S1C
HC_S1E:
        tst     tmp3
        brne    PC+2
        rjmp    HC_ERR                    ; пустая строка запрещена
        ; feasibility при текущем t1_interval: len*10000 <= interval*BAUD
        mov     tmp2, tmp3                ; tmp2 = новая длина
        lds     r24, t1_interval
        lds     r25, t1_interval+1
        rcall   feasible2                 ; проверка interval(r25:r24) vs len(tmp2)
        tst     tmp
        brne    PC+2
        rjmp    HC_ERR
        ; ок — копируем в str1_buf
        ldi     XL, low(rx_buf)
        ldi     XH, high(rx_buf)
        ldi     ZL, low(str1_buf)
        ldi     ZH, high(str1_buf)
        mov     tmp3, tmp2
        in      tmp4, SREG
        cli
HC_S1W:
        ld      tmp, X+
        st      Z+, tmp
        dec     tmp3
        brne    HC_S1W
        sts     str1_len, tmp2
        out     SREG, tmp4
        rjmp    HC_OK
HC_S2:
        ld      tmp, Z+
        cpi     tmp, '='
        breq    PC+2
        rjmp    HC_ERR
        ldi     XL, low(rx_buf)
        ldi     XH, high(rx_buf)
        clr     tmp3
HC_S2C:
        ld      tmp, Z+
        tst     tmp
        breq    HC_S2E
        cpi     tmp3, STR_MAX
        brlo    PC+2
        rjmp    HC_ERR
        st      X+, tmp
        inc     tmp3
        rjmp    HC_S2C
HC_S2E:
        tst     tmp3
        brne    PC+2
        rjmp    HC_ERR
        mov     tmp2, tmp3
        lds     r24, t2_interval
        lds     r25, t2_interval+1
        rcall   feasible2
        tst     tmp
        brne    PC+2
        rjmp    HC_ERR
        ldi     XL, low(rx_buf)
        ldi     XH, high(rx_buf)
        ldi     ZL, low(str2_buf)
        ldi     ZH, high(str2_buf)
        mov     tmp3, tmp2
        in      tmp4, SREG
        cli
HC_S2W:
        ld      tmp, X+
        st      Z+, tmp
        dec     tmp3
        brne    HC_S2W
        sts     str2_len, tmp2
        out     SREG, tmp4
        rjmp    HC_OK

HC_OK:
        rcall   send_ok
        rjmp    HC_RET
HC_ERR:
        rcall   send_err
HC_RET:
        pop     XH
        pop     XL
        pop     ZH
        pop     ZL
        pop     tmp4
        pop     tmp3
        pop     tmp2
        pop     tmp
        ret

; =====================================================================
; parse_num — десятичное число из Z+ -> r25:r24; tmp=1 ок / 0 ошибка.
; Стоп на нулевом байте или нецифре.
; =====================================================================
parse_num:
        push    tmp2
        push    tmp3
        clr     r24
        clr     r25
        ld      tmp2, Z
        rcall   is_digit
        tst     tmp
        breq    PN_FAIL                   ; пустое/нецифра сразу
PN_LOOP:
        ld      tmp2, Z
        rcall   is_digit
        tst     tmp
        breq    PN_END
        ld      tmp2, Z+
        subi    tmp2, '0'
        ; r25:r24 = r25:r24*10 + tmp2
        ldi     tmp3, 10
        mul     r24, tmp3
        movw    r24, r0
        mul     r25, tmp3
        add     r1, r0
        mov     r25, r1
        add     r24, tmp2
        clr     tmp3
        adc     r25, tmp3
        brcs    PN_FAIL                   ; переполнение
        rjmp    PN_LOOP
PN_END:
        ; interval == 0 -> ошибка
        mov     tmp, r24
        or      tmp, r25
        breq    PN_FAIL
        ldi     tmp, 1
        rjmp    PN_OUT
PN_FAIL:
        clr     tmp
PN_OUT:
        pop     tmp3
        pop     tmp2
        ret

is_digit:
        cpi     tmp2, '0'
        brlo    ID_NO
        cpi     tmp2, '9'+1
        brsh    ID_NO
        ldi     tmp, 1
        ret
ID_NO:
        clr     tmp
        ret

; =====================================================================
; feasible — вариант для "T<ms>": r25:r24 = новый интервал (мс),
; tmp2 = текущая длина строки. Проверка: interval*BAUD >= len*10000.
; feasible2 — вариант для "STR": r25:r24 = текущий интервал,
; tmp2 = новая длина. Логика та же.
; Возврат: tmp=1 ок / 0 ошибка.
; =====================================================================
feasible:
feasible2:
        ; вход: r25:r24 = интервал (мс), tmp2 = длина строки (байт)
        ; проверка: interval*BAUD >= len*10000
        ; сохраняет r24, r25 и tmp2 (все восстанавливаются)
        push    r16
        push    r17
        push    r18
        push    r19
        push    r20
        push    r21
        push    r22
        push    r23
        ; --- lhs = interval * BAUD ---
        push    tmp2                      ; tmp2=r17=m16rH — вход mul16, сохранить len
        mov     m16rL, r24
        mov     m16rH, r25
        ldi     m16sL, low(BAUD)
        ldi     m16sH, high(BAUD)
        rcall   mul16                     ; -> r23:r22:r21:r20
        pop     tmp2                      ; восстановить len
        push    r20                       ; сохранить lhs на стек
        push    r21
        push    r22
        push    r23
        ; --- rhs = len * 10000 ---
        mov     m16rL, tmp2               ; tmp2 -> r16
        clr     m16rH
        ldi     m16sL, low(10000)
        ldi     m16sH, high(10000)
        rcall   mul16                     ; -> r23:r22:r21:r20 = rhs
        ; --- lhs -> r19:r18:r17:r16 ---
        pop     r19                       ; lhs MSB
        pop     r18
        pop     r17
        pop     r16                       ; lhs LSB
        ; --- сравнение: lhs >= rhs ? ---
        cp      r16, r20
        cpc     r17, r21
        cpc     r18, r22
        cpc     r19, r23
        brsh    FS_OK
        clr     tmp
        rjmp    FS_OUT
FS_OK:
        ldi     tmp, 1
FS_OUT:
        pop     r23
        pop     r22
        pop     r21
        pop     r20
        pop     r19
        pop     r18
        pop     r17
        pop     r0                        ; tmp=r16 — возвращаемое значение, не восстанавливаем
        ret

; =====================================================================
; mul16 — беззнаковое 16x16 -> 32 (AVR200)
; вход: m16rH:m16rL * m16sH:m16sL
; выход: mres3:mres2:mres1:mres0 (r23:r22:r21:r20)
; =====================================================================
mul16:
        push    tmp
        push    tmp2
        push    r24
        clr     mres2
        clr     mres3
        mul     m16rL, m16sL
        movw    mres0, r0
        mul     m16rH, m16sH
        movw    mres2, r0
        mul     m16rH, m16sL
        add     mres1, r0
        adc     mres2, r1
        clr     r24
        adc     mres3, r24
        mul     m16rL, m16sH
        add     mres1, r0
        adc     mres2, r1
        adc     mres3, r24
        pop     r24
        pop     tmp2
        pop     tmp
        ret

; =====================================================================
; send_ok / send_err — ответы по USART (из main-контекста)
; =====================================================================
send_ok:
        ldi     arg, 'O'
        rcall   tx_push
        ldi     arg, 'K'
        rcall   tx_push
        rjmp    send_crlf
send_err:
        ldi     arg, 'E'
        rcall   tx_push
        ldi     arg, 'R'
        rcall   tx_push
        ldi     arg, 'R'
        rcall   tx_push
send_crlf:
        ldi     arg, 0x0D
        rcall   tx_push
        ldi     arg, 0x0A
        rcall   tx_push
        ret
