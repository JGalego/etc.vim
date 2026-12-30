Output build/block.gif
Source look.tape

Hide
Type "nvim --noplugin -u init.vim -i NONE -n -c 'Scene block'"
Enter
Sleep 1200ms
Show

Sleep 700ms
Type@35ms "cc// First Name"
Enter
Type@35ms "get firstName() {"
Enter
Type@35ms "  return this.row.first_name"
Enter
Ctrl+D
Type "}"
Escape
Sleep 500ms
Type "j"
Sleep 150ms
Type "g."
Sleep 200ms
Type "3j"
Wait+Screen /do it/
Sleep 2600ms
Enter
Sleep 900ms

Hide
Type ":Scene end"
Enter
Sleep 300ms
