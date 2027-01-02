# Cuts the icon fonts down to the ones the apps use, and writes their codes for Kotlin.
import re,subprocess,sys
root,src,venv=sys.argv[1:4]
names=set(re.findall(r'i\("\w+", "(\w+)"',open(root+'/kotlin/core/src/main/kotlin/com/aaronksears/courseload/core/ClassIcon.kt').read()))
names|=set('''sunny calendar_month add_circle graphic_eq sticky_note_2 search mic add check close chevron_right chevron_left keyboard_arrow_down keyboard_arrow_up arrow_back arrow_forward more_horiz edit delete
play_arrow pause stop star palette settings warning check_circle radio_button_checked pause_circle event schedule timer workspace_premium repeat school open_in_new language attach_file upload_file cloud_upload download
open_in_full unfold_more notes checklist battery_full_alt content_copy image refresh lightbulb sell replay text_fields bookmark wifi_off bolt drag_indicator remove crop_square calendar_view_day history_edu folder photo_camera mic_off screen_lock_portrait percent class person flag done_all arrow_upward arrow_downward description tune assignment auto_stories battery_charging_full edit_calendar edit_note event_note expand_more quiz format_bold format_italic strikethrough_s format_size format_list_bulleted format_list_numbered link undo alternate_email insert_photo draft hourglass_empty filter_list share slideshow add_photo_alternate auto_awesome do_not_disturb_on archive info format_ink_highlighter code function draw edit_square calendar_today cloud_off check_box check_box_outline_blank'''.split())
codes=dict(l.split() for l in open(src+'/syms.codepoints'))
missing=sorted(n for n in names if n not in codes)
if missing: sys.exit('missing: '+' '.join(missing))
names=sorted(names)
for f in ('sym0','sym1'):
    subprocess.run([venv+'/bin/pyftsubset',f'{src}/{f}.ttf','--unicodes='+','.join('U+'+codes[n] for n in names),'--layout-features=','--no-hinting',f'--output-file={root}/kotlin/look/fonts/{f}.ttf'],check=True)
open(root+'/kotlin/look/src/commonMain/kotlin/com/aaronksears/courseload/look/Symbols.kt','w').write('package com.aaronksears.courseload.look\n\n/** Where each icon is in the two symbol fonts (Material Symbols Rounded, kotlin/look/fonts). Made by kotlin/look/symbols.py. */\ninternal val symbols = mapOf(\n'+''.join(f'    "{n}" to 0x{codes[n]},\n' for n in names)+')\nfun hasSymbol(name: String) = name in symbols\n')
print(len(names),'icons')
