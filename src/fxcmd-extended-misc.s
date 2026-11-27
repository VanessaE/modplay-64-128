; "Extended commands" common stuff and misc command routines
;
; like primary commands, these need a track number in .Y

start_extended_effect
	stx sequencer_temp_x
	ldx seq_command_arguments,y
	lda divide_by_16_table,x
	tax
	lda extended_effect_command_jump_table_highs,x
	sta start_extended_effect_vec+2
	beq dont_start_extended_effect
	lda extended_effect_command_jump_table_lows,x
	sta start_extended_effect_vec+1

	start_extended_effect_vec
		jsr $1234

	dont_start_extended_effect

	ldx sequencer_temp_x
rts

; run before each tick of the row is mixed.  only ECx needs that:  it silences
; the track at the start of tick x, counting from 0, by setting its volume to
; zero.  the sample keeps playing, so a later volume command can bring it back.
; if x isn't less than the speed, nothing happens.

run_extended_effect
	lda seq_command_arguments,y
	and #$f0
	cmp #$c0
	bne +
	lda seq_command_arguments,y
	and #$0f
	clc
	adc seq_ticks_counter				; this counts down from the speed, so
	cmp seq_ticks_per_division			; tick x is when x + counter = speed
	bne +
	lda #0
	jmp set_volume
+

; ECx has nothing to do when the row starts, but it needs an entry in the table
; below, or the row data visualizer shows it as unimplemented.

extcmd_cut_sample
rts

extcmd_set_fine_tune
	lda seq_command_arguments,y
	and #$0f
	sta current_fine_tune_values,y
rts

extended_effect_command_jump_table_lows
	!byte 0 ; filter on/off
	!byte <extcmd_fine_slide_up
	!byte <extcmd_fine_slide_down
	!byte 0 ; glissando on/off
	!byte 0 ; vibrato waveform
	!byte <extcmd_set_fine_tune
	!byte 0 ; loop pattern
	!byte 0 ; tremolo waveform
	!byte 0 ; [unused]
	!byte 0 ; retrigger sample
	!byte <extcmd_fine_vol_slide_up
	!byte <extcmd_fine_vol_slide_down
	!byte <extcmd_cut_sample ; (see run_extended_effect)
	!byte 0 ; delay sample start
	!byte 0 ; delay pattern
	!byte 0 ; invert loop

extended_effect_command_jump_table_highs
	!byte 0 ; filter on/off
	!byte >extcmd_fine_slide_up
	!byte >extcmd_fine_slide_down
	!byte 0 ; glissando on/off
	!byte 0 ; vibrato waveform
	!byte >extcmd_set_fine_tune
	!byte 0 ; loop pattern
	!byte 0 ; tremolo waveform
	!byte 0 ; [unused]
	!byte 0 ; retrigger sample
	!byte >extcmd_fine_vol_slide_up
	!byte >extcmd_fine_vol_slide_down
	!byte >extcmd_cut_sample
	!byte 0 ; delay sample start
	!byte 0 ; delay pattern
	!byte 0 ; invert loop
