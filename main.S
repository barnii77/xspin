	; x86_64 assembly space invaders!

	; NOTE:
	; I use my own shitty calling convention here.
	; All registers are caller-saved. All arguments are pushed to the stack from right to left. Return values via stack, too.

	bits 64
	section .text
	global _start


%define WIDTH 21
%define HEIGHT 11
%define OUT_OF_BOUNDS -1


_start:
	enter 0, 0
	call init
	call main
	call exit


main:
	enter 0, 0

.loop:
	; read input
	push qword 0	; allocate return value
	call read_input_char
	mov rax, [rsp]
	add rsp, 8
	cmp rax, 'a'
	jne .check_right
.move_left:
	mov rax, [player_x]
	cmp rax, 0
	je .projectiles_tick
	sub rax, 1
	mov [player_x], rax
.check_right:
	cmp rax, 'd'
	jne .check_q
.move_right:
	mov rax, [player_x]
	cmp rax, WIDTH-1
	je .projectiles_tick
	add rax, 1
	mov [player_x], rax
.check_q:
	cmp rax, 'q'
	je exit
.check_shoot:
	cmp rax, ' '
	jne .projectiles_tick
	mov rax, -1	; y velocity (up)
	push rax
	mov rax, [player_y]
	dec rax
	push rax
	mov rax, [player_x]
	push rax
	call spawn_projectile
	add rsp, 24

.projectiles_tick:
	xor rcx, rcx
.projectiles_tick_loop:
	; NOTE: until .continue_fr, this is just an assertion (useful for debugging)
	cmp rcx, projectile_positions.len_half
	jge .entities_tick
	mov rax, [projectile_positions+rcx*2]
	cmp rax, OUT_OF_BOUNDS
	je .expect_y_oob
	mov rax, [projectile_positions+8+rcx*2]
	cmp rax, OUT_OF_BOUNDS
	je exit_error
	jmp .continue_fr
.expect_y_oob:
	mov rax, [projectile_positions+8+rcx*2]
	cmp rax, OUT_OF_BOUNDS
	jne exit_error
.continue_fr:
	cmp rcx, projectile_positions.len_half
	jge .entities_tick
	mov rax, [projectile_positions+8+rcx*2]
	cmp rax, OUT_OF_BOUNDS
	je .continue
	mov rbx, [projectile_vel_y+rcx]
	add rax, rbx
	cmp rax, HEIGHT
	jge .despawn
	cmp rax, 0
	jge .apply_vel
	; else despawn
.despawn:
	mov rax, OUT_OF_BOUNDS
	mov [projectile_positions+rcx*2], rax
	; fallthrough
.apply_vel:
	mov [projectile_positions+8+rcx*2], rax
.continue:
	add rcx, 8
	jmp .projectiles_tick_loop

.entities_tick:
	mov rsi, entity_positions
.entities_tick_loop:
	cmp rsi, entity_positions.end
	jge .clear_term

	; check if entity is alive
	mov rax, [rsi]
	cmp rax, OUT_OF_BOUNDS
	je .entity_collision_resolved
	; check if entity should shoot
	mov rax, [tick_counter]
	mov rbx, rsi
	shr rbx, 4	; rbx = index of entity
	add rax, rbx
	test rax, 0xF	; every 16 ticks
	jnz .entities_tick_loop_handle_die
	cmp rsi, player_x	; this logic does not apply to player (but to all enemies)
	je .entities_tick_loop_handle_die
	; spawn a shot
	push rsi
	mov rax, 1	; y velocity (down)
	push rax
	mov rax, [rsi+8]
	inc rax
	push rax
	mov rax, [rsi]
	push rax
	call spawn_projectile
	add rsp, 24
	pop rsi

.entities_tick_loop_handle_die:
	push rsi	; preserve (caller-saved)

	mov rax, [rsi+8]
	push rax
	mov rax, [rsi]
	push rax
	push rax	; make space for return value
	call check_projectile_collisions
	mov rax, [rsp]
	add rsp, 24

	pop rsi

	cmp rax, 0
	je .entity_collision_resolved
	; handle collision (kill)
.entity_dies:	; NOTE: this label is here for debugging
	mov rax, OUT_OF_BOUNDS
	mov [rsi], rax
	mov [rsi+8], rax
.entity_collision_resolved:
	add rsi, 16
	jmp .entities_tick_loop

.clear_term:
	call clear_screen

.draw_player:
	mov rax, [player_y]
	push rax
	mov rax, [player_x]
	push rax
	call move_cursor_to
	add rsp, 16

	mov rax, player_char.len
	push rax
	mov rax, player_char
	push rax
	call output
	add rsp, 16

.draw_enemies:
	mov rsi, enemy_positions
.draw_enemies_loop:
	mov rax, [rsi]
	cmp rax, OUT_OF_BOUNDS
	je .skip_render
	mov rax, [rsi+8]
	cmp rax, OUT_OF_BOUNDS
	je .skip_render

	push rsi	; preserve (caller-saved)

	push rax
	mov rax, [rsi]
	cmp rax, OUT_OF_BOUNDS
	push rax
	call move_cursor_to
	add rsp, 16

	mov rax, enemy_char.len
	push rax
	mov rax, enemy_char
	push rax
	call output
	add rsp, 16

	pop rsi

.skip_render:
	add rsi, 16
	cmp rsi, enemy_positions.end
	jl .draw_enemies_loop

.draw_projectiles:
	mov rsi, projectile_positions
.draw_projectiles_loop:
	cmp rsi, projectile_positions.end
	jge .check_game_over

	push rsi

	mov rax, [rsi]
	cmp rax, OUT_OF_BOUNDS
	je .skip_render_projectile
	mov rax, [rsi+8]
	cmp rax, OUT_OF_BOUNDS
	je .skip_render_projectile
	push rax
	mov rax, [rsi]
	push rax
	call move_cursor_to
	add rsp, 16

	mov rax, projectile_char.len
	push rax
	mov rax, projectile_char
	push rax
	call output
	add rsp, 16

	pop rsi

.skip_render_projectile:
	add rsi, 16
	jmp .draw_projectiles_loop

.check_game_over:
	mov rax, [player_x]
	cmp rax, OUT_OF_BOUNDS
	je .player_dead
	mov rax, [player_y]
	cmp rax, OUT_OF_BOUNDS
	je .player_dead

	; check winning conditions (no enemies)
	mov rsi, enemy_positions
.check_all_enemies_dead_loop:
	cmp rsi, enemy_positions.end
	jge .no_enemies_alive
	mov rax, [rsi]
	cmp rax, OUT_OF_BOUNDS
	jne .wait_delta_time	; alive enemy found
	add rsi, 8
	jmp .check_all_enemies_dead_loop
.no_enemies_alive:
	; player won
	call clear_screen
	mov rax, game_won.len
	push rax
	mov rax, game_won
	push rax
	call output
	add rsp, 16
	jmp exit

.player_dead:
	call clear_screen
	mov rax, game_over.len
	push rax
	mov rax, game_over
	push rax
	call output
	add rsp, 16
	jmp exit

.wait_delta_time:
	; move cursor outside of the screen so it does not annoy
	mov rax, HEIGHT
	push rax
	mov rax, WIDTH
	push rax
	call move_cursor_to
	add rsp, 16

	; wait 0.05 seconds
	mov rax, 35	; nanosleep syscall
	mov rdi, nanosleep_timespec
	mov rsi, 0	; null (we don't care about remaining time)
	syscall

.enter_next_iter:
	mov rax, [tick_counter]
	inc rax
	mov [tick_counter], rax

	jmp .loop

.over:
	leave
	ret


check_projectile_collisions:	; long check_projectile_collisions(long x, long y)
	enter 0, 0
	xor rax, rax
	mov [rbp+16], rax	; zero out return value initially (no collision)
	mov rax, [rbp+24]
	mov rbx, [rbp+32]
	cmp rax, OUT_OF_BOUNDS
	je .done
	mov rsi, projectile_positions
.loop:
	cmp rsi, projectile_positions.end
	jge .done
	mov rcx, [rsi]		; projectile x
	mov rdx, [rsi+8]	; projectile y
	cmp rax, rcx
	jne .continue
	cmp rbx, rdx
	jne .continue
	; collision
	mov rax, 1	; true
	mov [rbp+16], rax
	jmp .done
.continue:
	add rsi, 16
	jmp .loop
.done:
	leave
	ret


spawn_projectile:	; spawn_projectile(long x, long y, long vy)
	enter 0, 0
	push rax	; make space for return value
	call find_empty_projectile_ptr
	mov rdi, [rsp]	; read return value
	add rsp, 8	; pop return value from stack
	mov rax, [rbp+16]
	mov [rdi], rax
	mov rax, [rbp+24]
	mov [rdi+8], rax
	; now store vy
	mov rax, [rbp+32]
	mov rcx, rdi
	sub rcx, projectile_positions
	shr rcx, 1	; 16 byte stride -> 8 byte stride
	mov [rcx+projectile_vel_y], rax
	leave
	ret


find_empty_projectile_ptr:	; long find_empty_projectile_index(void)
	enter 0, 0
	mov rsi, projectile_positions
	mov rax, 0x8000000000000000	; this number is chosen to deliberately cause a segfault if this index is ever accessed (i.e. if we ever run out of space)
	mov [rbp+16], rax
.loop:
	cmp rsi, projectile_positions.end
	jge .done
	mov rax, [rsi]
	cmp rax, OUT_OF_BOUNDS
	je .found
	mov rax, [rsi+8]
	cmp rax, OUT_OF_BOUNDS
	je exit_error	; failed assertion (if x is in bounds, y must be too, and vice versa)
	add rsi, 16
	jmp .loop
.found:
	mov rax, [rsi+8]
	cmp rax, OUT_OF_BOUNDS
	jne exit_error	; failed assertion (if x is out of bounds, y must be too, and vice versa)
	mov [rbp+16], rsi
	jmp .done
.done:
	leave
	ret


move_cursor_to:	; move_cursor_to(long x, long y)
	enter 0, 0

	mov rax, move_cursor_seq_begin.len
	push rax
	mov rax, move_cursor_seq_begin
	push rax
	call output
	add rsp, 16

	; print y+1
	mov rax, [rbp+24]
	add rax, 1
	push rax
	call print_int
	add rsp, 8

	mov rax, move_cursor_seq_sep.len
	push rax
	mov rax, move_cursor_seq_sep
	push rax
	call output
	add rsp, 16

	; print x+1
	mov rax, [rbp+16]
	add rax, 1
	push rax
	call print_int
	add rsp, 8

	mov rax, move_cursor_seq_end.len
	push rax
	mov rax, move_cursor_seq_end
	push rax
	call output
	add rsp, 16

	leave
	ret


print_int:	; print_int(int v)
	; The algo will produce the digits in reverse order. Therefore we need a buffer.
	enter 0, 0

	mov eax, [rbp+16]
	mov rcx, 0
.loop:
	mov edx, 0
	mov ebx, 10
	div ebx
	add edx, '0'
	mov [print_int_buf+rcx], dl
	inc rcx
	cmp eax, 0
	jne .loop

	; reverse the buffer
	mov rsi, print_int_buf
	lea rdi, [rcx + print_int_buf - 1]
.reverse_loop:
	cmp rsi, rdi
	jge .print_buf
	mov al, [rsi]
	mov bl, [rdi]
	mov [rdi], al
	mov [rsi], bl
	inc rsi
	dec rdi
	jmp .reverse_loop

.print_buf:
	push rcx
	mov rax, print_int_buf
	push rax
	call output
	add rsp, 16

	leave
	ret


read_input_char:	; char read_input_char(void)
	enter 0, 0
	mov rax, 0	; read
	mov rdi, 0	; stdin
	mov rsi, next_char_buf
	mov rdx, 1
	syscall

	; rax now contains n_read
	cmp rax, 1
	je .char_read
	; no input available
	cmp rax, 0
	jl .no_char_read
	; error
	jmp exit_error

.no_char_read:
	; write \0 char to buf
	xor al, al
	mov [next_char_buf], al
	; fallthrough

.char_read:
	mov al, [next_char_buf]
	mov [rbp+16], al
	leave
	ret


clear_screen:	; clear_screen(void)
	enter 0, 0
	mov rax, clear_screen_seq.len
	push rax
	mov rax, clear_screen_seq
	push rax
	call output
	add rsp, 16
	leave
	ret


output:	; output(char *buf, long n)
	enter 0, 0
	mov rax, 1
	mov rdi, 1
	mov rsi, [rbp+16]
	mov rdx, [rbp+24]
	syscall
	leave
	ret


enable_raw_mode:
	enter 0, 0

	; read __kernel_termios struct
	mov rax, 16	; ioctl
	mov rdi, 0	; stdin
	mov rsi, 0x5401	; TCGETS
	mov rdx, kernel_termios_struct_tmp
	syscall

	; preserve for restoring on exit
	push qword 36	; sizeof(__kernel_termios)
	mov rax, kernel_termios_struct_tmp
	push rax
	mov rax, kernel_termios_struct_orig
	push rax
	call memcpy
	add rsp, 24

	; modify
	; 1. disable ECHO|ICANON on c_lflags
	mov rax, [kernel_termios_struct_tmp+12]
	mov rbx, 0x12	; ECHO | ICANON
	not rbx
	and rax, rbx
	mov [kernel_termios_struct_tmp+12], rax
	; 2. disable OPOST on c_oflags
	mov rax, [kernel_termios_struct_tmp+4]
	mov rbx, 0x1	; OPOST
	not rbx
	and rax, rbx
	mov [kernel_termios_struct_tmp+4], rax

	; write back
	mov rax, 16
	mov rdi, 0
	mov rsi, 0x5404
	mov rdx, kernel_termios_struct_tmp
	syscall

	leave
	ret


disable_raw_mode:
	enter 0, 0
	; restore original termios struct
	mov rax, 16
	mov rdi, 0
	mov rsi, 0x5404
	mov rdx, kernel_termios_struct_orig
	syscall
	leave
	ret


set_stdin_o_nonblock:
	enter 0, 0
	mov rax, 16
	mov rdi, 0
	mov rsi, 0x5421	; FIONBIO - pre-posix-standardization variant of fcntl(O_NONBLOCK)
	push dword 1	; int opt = 1
	mov rdx, rsp	; arg3 = &opt
	syscall
	add rsp, 4	; popd 1
	leave
	ret


memcpy:	; memcpy(char *dest, char *src, long n)
	enter 0, 0
	mov rdi, [rbp+16]
	mov rsi, [rbp+24]
	mov rcx, [rbp+32]

	test rcx, rcx
	jz .done

.copy_byte:
	mov al, [rsi]
	mov [rdi], al
	inc rsi
	inc rdi
	dec rcx
	jnz .copy_byte

.done:
	leave
	ret


init:	; init(void)
	enter 0, 0
	call enable_raw_mode
	call set_stdin_o_nonblock
	leave
	ret


exit:
	call disable_raw_mode
	mov rax, 60
	mov rdi, 0
	syscall


exit_error:
	call disable_raw_mode
	mov rax, 60
	mov rdi, 1
	syscall


section .data
next_char_buf: db 0
align 8
tick_counter: dq 0
; NOTE: these belong together and must be directly adjacent in memory so the player can be treated like enemies using entity_positions
align 8
entity_positions:
player_x: dq 10
player_y: dq 9
enemy_positions: dq 1,0, 5,0, 9,0, 13,0, 17,0
.end:
entity_positions.end:
align 8
projectile_positions: times 2*400 dq OUT_OF_BOUNDS
.len: equ $ - projectile_positions
.end:
.len_half: equ .len / 2
align 8
projectile_vel_y: times 400 dq OUT_OF_BOUNDS
.end:


section .rodata
clear_screen_seq: db 0x1b, "[2J"
.len: equ $ - clear_screen_seq
move_cursor_seq_begin: db 0x1b, "["
.len: equ $ - move_cursor_seq_begin
move_cursor_seq_sep: db ";"
.len: equ $ - move_cursor_seq_sep
move_cursor_seq_end: db "H"
.len: equ $ - move_cursor_seq_end
player_char: db "^"
.len: equ $ - player_char
enemy_char: db "&"
.len: equ $ - enemy_char
projectile_char: db "*"
.len: equ $ - projectile_char
align 8
nanosleep_timespec: dq 0, 50000000
game_over: db 13, "Game Over!", 13, 10, 0
.len: equ $ - game_over
game_won: db 13, "You Won!", 13, 10, 0
.len: equ $ - game_won


align 8
section .bss
kernel_termios_struct_tmp: resb 40
kernel_termios_struct_orig: resb 40
print_int_buf: resb 24
.end:
.len: equ $ - print_int_buf
