Output build/ask/
Source look.tape
# half as large again as the other scenes, for the HD film
Set FontSize 33
Set Width 1800
Set Height 1080
Set Padding 30

Hide
Type "nvim --noplugin -u init.vim -i NONE -n -c 'Scene ask'"
Enter
Sleep 1500ms
Show

Sleep 1500ms
Type 'Icall Star("'
Escape
Sleep 100ms
Type 'f,s", "'
Escape
Sleep 100ms
Type 'A")'
Escape
Sleep 500ms
Type "g."
Sleep 200ms
Type "G"
Wait+Screen /do it/
Sleep 1300ms
Type "G"
Wait+Screen /9096 /
Sleep 1300ms
Enter
Sleep 700ms
Type ":w | so %"
Sleep 400ms
Enter
Sleep 300ms

Hide
Type ":Scene end"
Enter
Sleep 300ms
