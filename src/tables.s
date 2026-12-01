; generate volume scaler tables
; these tables scale the amplitude of the sample data according to the volume
; the mod asks for, converts the signed samples to unsigned, and downscales
; the resolution of the final numbers according to the needs of the audio
; driver.

; the pitch value sets the step rate table values that the mixer code adds to
; update its fetch pointers. the lookaheads will be based on 1/16 those rates.
;
; for the pitch value, a larger value gives higher pitches
; for the tempo value, a larger value gives a slower tempo
;
; the pitch values are 16 * 3546895 (the PAL Amiga's Paula clock) / CPU
; clock, in 8.8 fixed point, so that both video standards play at PAL
; ProTracker pitch.  the tempo values are 2.5 * CPU clock / 16, i.e. the
; number of 16-sample blocks per tick, times the ISR interval and the BPM.

pitch_fine_adjust_constant_pal = 14746		; 57.60
pitch_fine_adjust_constant_ntsc = 14205		; 55.49

tempo_fine_adjust_constant_pal = 153945
tempo_fine_adjust_constant_ntsc = 159801


; enter with .A = desired output resolution
; how many times each generator steps the progress bar, when there is one.  the
; counts are chosen so that a step takes about the same time in all three.

REGEN_STEPS_VOLUME = 64		; once per volume level
REGEN_STEPS_TEMPO = 14		; once per 16 tempos, from 32 to 255
REGEN_STEPS_PERIOD = 108	; once per 16 periods, from 57 to 1791

!ifndef turbo_available {

; step the progress bar, if there is one.  trashes .A, .X and .Y.

regen_progress_tick
	bit allow_regen_msg
	bpl +

	!ifdef c128 {
		; the C128's update_progress_bar uses fill_copy_target, and so do the
		; generators
		lda fill_copy_target
		pha
		lda fill_copy_target+1
		pha
	}

	jsr update_progress_bar

	!ifdef c128 {
		pla
		sta fill_copy_target+1
		pla
		sta fill_copy_target
	}
  +
rts

}

generate_volume_tables
	lda #<volume_table
	sta fill_copy_target
	lda #>volume_table
	sta fill_copy_target+1

	lda #0
	sta bval_cnt			; byte value counter
	sta vol_cnt				; volume counter

-	lda bval_cnt

	ldx vol_cnt			; for the highest volume, don't bother applying any
	cpx #63				; scaling.
	beq noscale

	jsr multiply_8x8 	; returns 14 bit value in 'product', MSB is in .A

	asl product			; multiply by 4 and use the result in .A. This is
	rol					; identical to dividing by 64, but it's faster.
	asl product
	rol
	sta product+1

; re-center the amplitude range to keep the middle sample value at $7f/80.

	sec
	lda #64
	sbc vol_cnt
	asl
	adc product+1

noscale

; divide the final value down to the resolution the audio driver needs

; the output of the table will be 3 or 7 bits in order to avoid excessive
; ROR's and CLC's in the mixer and ISRs, at a cost of one or two steps of
; the output range (e.g. 0-14 instead of 0-15, 0-254 vs. 0-255, etc).

; anything other than 3, 6, or 7 selects 2-bit mode

	ldx volume_tables_resolution
	cpx #3
	beq use3bit
	cpx #6
	beq use6bit
	cpx #7
	beq use7bit

	lsr

use3bit
	lsr
	lsr
	lsr

use6bit
	lsr

use7bit
	lsr
	ldy bval_cnt
	sta (fill_copy_target),y
	inc bval_cnt
	bne -

	inc fill_copy_target+1
	inc vol_cnt

	!ifndef turbo_available {
		jsr regen_progress_tick
	}

	lda vol_cnt

	cmp #64
	bne -
rts

; add half of the 24-bit divisor to the 32-bit dividend, so that the
; quotient of the division which follows is rounded to the nearest value.
; trashes .A

round_dividend
	lda divisor+2
	lsr
	pha
	lda divisor+1
	ror
	pha
	lda divisor
	ror									; the low byte of half the divisor

	clc
	adc dividend
	sta dividend
	pla
	adc dividend+1
	sta dividend+1
	pla
	adc dividend+2
	sta dividend+2
	bcc +
	inc dividend+3
  +
rts

generate_tempo_table
	lda #0
	ldy #31
-	sta tempo_table_fracts,y
	sta tempo_table_lows,y
	dey
	bpl -

	ldx #32 ; entries 0-31 are unused.

	lda isr_trigger_interval
	sta multiplicand_a
	lda isr_trigger_interval+1
	sta multiplicand_a+1

-	stx temp_abs_x
	stx multiplicand_b
	lda #0
	sta multiplicand_b+1

	sec
	jsr multiply_16x16

	lda #0
	sta dividend

	bit pal_flag
	bmi +

	lda #<tempo_fine_adjust_constant_ntsc
	sta dividend+1
	lda #>tempo_fine_adjust_constant_ntsc
	sta dividend+2
	lda #^tempo_fine_adjust_constant_ntsc ; "^" means "bank" e.g. bits 16-23
	jmp ++

+	lda #<tempo_fine_adjust_constant_pal
	sta dividend+1
	lda #>tempo_fine_adjust_constant_pal
	sta dividend+2
	lda #^tempo_fine_adjust_constant_pal ; "^" means "bank" e.g. bits 16-23

++	sta dividend+3
	lda product
	sta divisor
	lda product+1
	sta divisor+1
	lda product+2
	sta divisor+2

	jsr round_dividend
	jsr divide_32by24

	ldx temp_abs_x
	lda quotient
	sta tempo_table_fracts,x
	lda quotient+1
	sta tempo_table_lows,x

	!ifndef turbo_available {
		txa
		and #$0f
		cmp #$0f
		bne +
		jsr regen_progress_tick
		ldx temp_abs_x
	  +
	}

	inx
	bne -
rts

generate_period_table
	lda #<pitch_fine_adjust_constant_pal
	ldx #>pitch_fine_adjust_constant_pal
	bit pal_flag
	bmi +
	lda #<pitch_fine_adjust_constant_ntsc
	ldx #>pitch_fine_adjust_constant_ntsc
+	sta multiplicand_a
	stx multiplicand_a+1

	lda isr_trigger_interval
	sta multiplicand_b
	lda isr_trigger_interval+1
	sta multiplicand_b+1

	sec
	jsr multiply_16x16		; we'll run this once and keep reusing the product

	ldy #57 * 2 + 1
	lda #0
-	dey
	sta steprate_lookup_table,y
	bne -

	lda #57					; will step through the entire period range.  the
	sta utility_counter		; highest note in octave 4 has a period of 57, so
	lda #0					; just ignore the rest.  technically the lowest
	sta utility_counter+1	; note should be 1712 but it's easier to fill the page.

	clc
	lda #<steprate_lookup_table
	adc #57 * 2
	sta fill_copy_target

	lda #>steprate_lookup_table
	adc #0
	sta fill_copy_target+1

; the constant is already scaled by 256, so dividing the product by the
; period gives the step rate in 8.8 fixed point.

-	lda #0
	sta dividend+3
	sta divisor+2

	lda product
	sta dividend
	lda product+1
	sta dividend+1
	lda product+2
	sta dividend+2

	lda utility_counter
	sta divisor
	lda utility_counter+1
	sta divisor+1

	jsr round_dividend
	jsr divide_32by24

	ldy #0
	lda quotient
	sta (fill_copy_target),y
	iny
	lda quotient+1
	sta (fill_copy_target),y

	clc							; for every step of the period value in
	lda fill_copy_target		; utility_counter, store two bytes in a row at
	adc #2						; (fill_copy_target), LSB first.
	sta fill_copy_target
	bcc +
	inc fill_copy_target+1

+	!ifndef turbo_available {
		lda utility_counter
		and #$0f
		bne ++
		jsr regen_progress_tick
	 ++
	}

	inc utility_counter
	bne +
	inc utility_counter+1

+	lda utility_counter+1
	cmp #7
	bne -
rts

; make sure ROMs are switched out before calling this one.

generate_note_number_lookup_table
	ldy #0
	lda #0
-	sta viz_note_number_lookup_table,y
	sta viz_note_number_lookup_table+$0600,y
	dey
	bne -

	lda #57
	sta utility_counter
	lda #0
	sta utility_counter+1

	clc
	lda #<viz_note_number_lookup_table
	adc #57
	sta fill_copy_target
	lda #>viz_note_number_lookup_table
	adc #0
	sta fill_copy_target+1

-	lda #<binsearch_note_period_table
	sta binsearch_low
	lda #>binsearch_note_period_table
	sta binsearch_low+1

	lda #<(binsearch_note_period_table + 118)
	sta binsearch_high
	lda #>(binsearch_note_period_table + 118)
	sta binsearch_high+1

	lda utility_counter
	sta binsearch_value
	lda utility_counter+1
	sta binsearch_value+1

	jsr binary_search

	; returns the address in memory of the exact match in binsearch_mid if
	;.C = 1, or the address of the closest match in binsearch_low if .C = 0 

	bcc +

	lda binsearch_mid			; the table uses 16-bit entries, so this will
	sbc #<binsearch_note_period_table ; return a value 0 to 118 in steps of 2.
	jmp ++

+	sec
	lda binsearch_low
	sbc #<binsearch_note_period_table
 
++	lsr							; divide by 2 and add 1 and now it's a note
	clc							; number 1-60
	adc #1

	ldy #0
	sta (fill_copy_target),y

	inc fill_copy_target
	bne +
	inc fill_copy_target+1

+	inc utility_counter
	bne +
	inc utility_counter+1

+	lda utility_counter
	cmp #<1712
	lda utility_counter+1
	sbc #>1712
	bcc -
rts

regenerate_tables_if_needed
	!ifndef c128 {
		!ifdef scpu {
			sta SCPU_ENABLE_HW_REGS
			lda #%10000100					; disable all local RAM echoing
			sta SCPU_OPTIMIZATION_MODE
			sta SCPU_DISABLE_HW_REGS
		}
	}

	jsr ram_driver_set_cycle_counts_vec
	jsr audio_set_isr_cycle_count
	jsr audio_set_volume_table_resolution

	jsr mixer_standard_set_cycle_count
	jsr isr_set_interval

	lda isr_trigger_interval
	cmp last_isr_trigger_interval
	bne .regen_at_least_one_table

	lda isr_trigger_interval+1
	cmp last_isr_trigger_interval+1
	bne .regen_at_least_one_table

	lda volume_tables_resolution
	cmp last_volume_tables_resolution 
	bne .regen_at_least_one_table
	jmp .regen_tables_exit

.regen_at_least_one_table
	!ifndef turbo_available {
		; say so, with a progress bar, if we're allowed to

		bit allow_regen_msg
		bpl +
		jsr regen_show_popup
	  +
	}

	lda volume_tables_resolution
	cmp last_volume_tables_resolution
	beq +
	sta last_volume_tables_resolution

	jsr generate_volume_tables

+	lda isr_trigger_interval
	cmp last_isr_trigger_interval
	bne +
	lda isr_trigger_interval+1
	cmp last_isr_trigger_interval+1
	beq .regen_tables_exit

+	lda isr_trigger_interval
	sta last_isr_trigger_interval
	lda isr_trigger_interval+1
	sta last_isr_trigger_interval+1

	jsr generate_tempo_table
	jsr generate_period_table

.regen_tables_exit

	!ifndef c128 {
		!ifdef scpu {
			sta SCPU_ENABLE_HW_REGS
			lda #%01000100				; optimize:  only echo $c000-$ffff to
			sta SCPU_OPTIMIZATION_MODE	; local RAM
			sta SCPU_DISABLE_HW_REGS
		}
	}
rts
