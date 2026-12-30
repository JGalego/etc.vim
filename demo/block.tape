Output build/block/
Source look.tape

Hide
Type "nvim --noplugin -u init.vim -i NONE -n -c 'Scene block'"
Enter
Sleep 1200ms
Show

Sleep 400ms
Type@25ms "cc// First Name"
Enter
Type@25ms "get firstName() {"
Enter
Type@25ms "  return this.row.first_name"
Enter
Ctrl+D
Type "}"
Escape
Sleep 300ms
Type "j"
Sleep 150ms
Type "g."
Sleep 200ms
Type "3j"
Wait+Screen /do it/
Sleep 2000ms
Enter
Sleep 600ms

Hide
Type ":Scene end"
Enter
Sleep 300ms
