	; x86_64 assembly space invaders!

	; NOTE:
	; I use my own shitty calling convention here.
	; All registers are caller-saved. All arguments are pushed to the stack from right to left. Return values via stack, too.

	bits 64
	section .text
	global _start


%define WIDTH 21
%define HEIGHT 10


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
	je .clear_term
	sub rax, 1
	mov [player_x], rax
.check_right:
	cmp rax, 'd'
	jne .check_q
.move_right:
	mov rax, [player_x]
	cmp rax, WIDTH-1
	je .clear_term
	add rax, 1
	mov [player_x], rax
.check_q:
	cmp rax, 'q'
	je exit

.clear_term:
	mov rax, clear_screen_seq.len
	push rax
	mov rax, clear_screen_seq
	push rax
	call output
	add rsp, 16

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

.draw_player_projectiles:
	; TODO

.draw_enemies:
	; TODO

.draw_enemy_projectiles:
	; TODO

.check_game_over:
	; TODO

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

	jmp .loop

.over:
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
	push 36	; sizeof(__kernel_termios)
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
player_x: dq 10
player_y: dq 9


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
nanosleep_timespec: dq 0, 10000000


align 8
section .bss
kernel_termios_struct_tmp: resb 36
kernel_termios_struct_orig: resb 36
print_int_buf: resb 18
.end:
.len: equ $ - print_int_buf
