; VIBRATO
;
; This follows the ProTracker replayer.  Each track has an 8-bit position in
; a sine wave, whose top six bits are used:  five to index a half-wave table,
; and the highest one for the sign.  On every tick of a row but the first,
;
;     delta  = (vibrato_sine_table[(position / 4) AND 31] * depth) / 128
;     period = note period + delta     (first half of the wave)
;     period = note period - delta     (second half)
;
; and then speed * 4 is added to the position, so one full cycle takes
; 64 / speed of those ticks.  The depth is in period units, about +/- 2 * y
; at the peak.
;
; The note period itself is never changed, only the step rate.  The first tick
; of every row plays the plain note, and a new note restarts the wave.  A zero
; speed or depth nibble re-uses the previous value.
;
; Test cases include "Into the Hypercube" and "Bodveizer".

; expects a track number in .Y

start_effect_vibrato
	lda seq_command_arguments,y
	and #$0f
	beq +
	sta last_vibrato_amplitudes,y

+	lda seq_command_arguments,y
	and #$f0
	beq +
	lsr									; keep the speed as the amount to add to
	lsr									; the position, i.e. speed * 4
	sta last_vibrato_rates,y
+
rts

run_effect_vibrato
	ldx current_vibrato_positions,y
	stx temp_zpbk_a						; bit 7 of this gives the sign
	txa
	clc
	adc last_vibrato_rates,y
	sta current_vibrato_positions,y

	txa
	lsr
	lsr
	and #$1f
	tax
	lda vibrato_sine_table,x
	ldx last_vibrato_amplitudes,y
	jsr multiply_8x8					; preserves .Y

	; divide by 128:  shift left once and take the high byte

	lda product
	asl
	lda product+1
	rol									; .A = delta, 0 to 29

	bit temp_zpbk_a
	bmi .subtract_delta

	clc
	adc current_note_periods_lows,y
	sta utility_pointer
	lda current_note_periods_highs,y
	adc #0
	jmp .check_limit

.subtract_delta
	eor #$ff
	sec
	adc current_note_periods_lows,y
	sta utility_pointer
	lda current_note_periods_highs,y
	sbc #0

	; don't go below the shortest period in the step rate table

.check_limit
	bne +								; .Z is from the high byte
	ldx utility_pointer
	cpx #57
	bcs +
	ldx #57
	stx utility_pointer

+	jsr steprate_lookup					; high byte in .A, low in utility_pointer
	ldx seq_current_track
	jmp set_pitch_from_lookup


run_effect_vibrato_plus_volume_slide
	jsr run_effect_vibrato
	ldy seq_current_track				; the pitch update doesn't preserve .Y
jmp run_effect_volume_slide


; if the previous row's command was one of the two vibrato variants, the track
; is still stepping at whatever rate the last tick of that row set, so go back
; to the plain note period.  (a following vibrato starts from there, too.)

; enter with .X = current command number and .Y = track number

stop_vibrato_check
	lda seq_prev_commands,y
	cmp #4
	beq +
	cmp #6
	bne ++

+	jsr set_pitch_by_table_lookup
	ldy seq_current_track
	ldx seq_commands,y
++
rts
