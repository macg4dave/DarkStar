# Personal files and settings of the home office computer. Sourced by pack.sh inside the guest root.
home=home/operator
mkdir -p $home/Desktop "$home/My documents/Letters" "$home/My documents/Pictures" $home/.config/gtk-3.0 $home/.config/pcmanfm/default $home/.config/libfm etc/acpi/PWRF
echo '127.0.0.1 localhost
10.77.0.1 start.home' > etc/hosts
rm -rf www/cgi-bin
cat > www/index.html <<'EOF'
<html><head><title>My start page</title></head><body bgcolor="#e8eef6" text="#202030" link="#003399">
<table width="100%" bgcolor="#336699"><tr><td><font color="white" size="5"><b>My start page</b></font></td></tr></table>
<p>This page is kept on this computer. The dial-up connection is not set up.</p>
<ul><li><a href="tips.html">Keyboard tips</a></li><li><a href="printer.html">Printer notes</a></li></ul>
<hr><font size="2">Last changed 12 October 2002</font></body></html>
EOF
echo '<html><head><title>Keyboard tips</title></head><body bgcolor="#e8eef6"><h2>Keyboard tips</h2><p><b>Ctrl+S</b> save<br><b>Ctrl+C</b> copy<br><b>Ctrl+V</b> paste<br><b>Alt+F4</b> close a window</p><a href="index.html">Back</a></body></html>' > www/tips.html
echo '<html><head><title>Printer notes</title></head><body bgcolor="#e8eef6"><h2>Printer notes</h2><p>Use the top tray. Clean the heads if lines go missing.</p><a href="index.html">Back</a></body></html>' > www/printer.html
cat > etc/acpi/PWRF/00000080 <<'EOF'
#!/usr/bin/busybox sh
echo off >/run/power
EOF
chmod +x etc/acpi/PWRF/00000080
cat > $home/.session <<'EOF'
pcmanfm --desktop --profile default &
exec jwm
EOF
cat > $home/.jwmrc <<'EOF'
<JWM>
<RootMenu onroot="3" label="Programs" labeled="true" height="22">
<Program label="My documents">pcmanfm "/home/operator/My documents"</Program>
<Program label="Text editor">mousepad</Program>
<Program label="Web browser">netsurf-gtk http://start.home/</Program>
<Program label="Terminal">xterm</Program>
<Separator/>
<Program label="Shut down">sh -c "echo off > /run/power"</Program>
</RootMenu>
<Tray x="0" y="-1" height="28" layer="above"><TrayButton label="Programs">root:3</TrayButton><TaskList maxwidth="180"/><Clock format="%H:%M"/></Tray>
<WindowStyle decorations="motif"><Font>DejaVu Sans-9:bold:antialias=false</Font><Width>4</Width><Height>21</Height><Corner>0</Corner>
<Foreground>#E4E0D6</Foreground><Background>#8A8A86</Background><Outline>#404040</Outline>
<Active><Foreground>#FFFFFF</Foreground><Background>#27456F</Background><Outline>#202020</Outline></Active></WindowStyle>
<TrayStyle decorations="motif"><Font>DejaVu Sans-9:antialias=false</Font><Background>#C9C5BB</Background><Foreground>#101010</Foreground><Outline>#6D6A63</Outline><Active><Background>#DEDAD0</Background><Foreground>#101010</Foreground></Active></TrayStyle>
<MenuStyle decorations="motif"><Font>DejaVu Sans-9:antialias=false</Font><Background>#C9C5BB</Background><Foreground>#101010</Foreground><Outline>#404040</Outline><Active><Background>#27456F</Background><Foreground>#FFFFFF</Foreground></Active></MenuStyle>
<Desktops width="1" height="1"/><DoubleClickSpeed>500</DoubleClickSpeed><FocusModel>click</FocusModel>
<Key mask="CA" key="t">exec:xterm</Key><Key mask="A" key="F4">close</Key><Key mask="A" key="Tab">nextstacked</Key>
</JWM>
EOF
cat > $home/.config/gtk-3.0/settings.ini <<'EOF'
[Settings]
gtk-theme-name=Adwaita
gtk-icon-theme-name=Tango
gtk-font-name=DejaVu Sans 9
gtk-xft-antialias=0
gtk-enable-animations=0
gtk-overlay-scrolling=0
gtk-primary-button-warps-slider=0
EOF
echo 'gtk-icon-theme-name="Tango"
gtk-font-name="DejaVu Sans 9"' > $home/.gtkrc-2.0
cat > $home/.config/gtk-3.0/gtk.css <<'EOF'
/* A plain bevelled look of the period, drawn from scratch. */
* { border-radius: 0; text-shadow: none; box-shadow: none; transition: none; }
window, .background, menubar, toolbar, notebook > header, statusbar { background: #c9c5bb; color: #101010; }
menubar, toolbar { border: none; padding: 1px; }
menubar > menuitem { padding: 2px 7px; }
button { background: #c9c5bb; background-image: none; color: #101010; border: 2px outset #efece4; padding: 2px 7px; min-height: 18px; }
button:active, button:checked { border-style: inset; background: #bab6ab; }
toolbar button { border: 1px solid transparent; }
toolbar button:hover { border: 1px outset #efece4; }
entry, textview, textview text, treeview.view, iconview { background: #ffffff; color: #101010; }
entry { border: 2px inset #b0aca2; background-image: none; min-height: 18px; padding: 1px 4px; }
scrolledwindow { border: 2px inset #b0aca2; }
scrollbar { background: #dedad0; }
scrollbar slider { background: #c9c5bb; border: 2px outset #efece4; min-width: 12px; min-height: 24px; margin: 0; }
menu, .menu, .context-menu { background: #c9c5bb; border: 2px outset #efece4; padding: 1px; }
menuitem { padding: 3px 8px; color: #101010; }
menuitem:hover, selection, *:selected { background: #27456f; color: #ffffff; }
EOF
printf '[*]\nwallpaper_mode=color\nwallpaper_common=1\ndesktop_bg=#3b6ea5\ndesktop_fg=#ffffff\ndesktop_shadow=#1d3f66\ndesktop_font=DejaVu Sans 9\nshow_documents=0\nshow_trash=0\nshow_mounts=0\n' > $home/.config/pcmanfm/default/desktop-items-0.conf
printf '[config]\nbm_open_method=0\n[ui]\nwin_width=600\nwin_height=420\nview_mode=icon\n' > $home/.config/pcmanfm/default/pcmanfm.conf
printf '[config]\nsingle_click=0\nquick_exec=1\nterminal=xterm\n[ui]\nbig_icon_size=32\n' > $home/.config/libfm/libfm.conf
entry() { printf '[Desktop Entry]\nType=Application\nName=%s\nIcon=%s\nExec=%s\n' "$2" "$3" "$4" > "$home/Desktop/$1.desktop"; chmod +x "$home/Desktop/$1.desktop"; }
entry 1 "My documents" folder 'pcmanfm "/home/operator/My documents"'
entry 2 "Text editor" accessories-text-editor mousepad
entry 3 "Web browser" web-browser 'netsurf-gtk http://start.home/'
entry 4 "Terminal" utilities-terminal xterm
echo 'xterm*background: #101418
xterm*foreground: #d8d8d0
xterm*faceName: DejaVu Sans Mono
xterm*faceSize: 10
xterm*geometry: 76x22' > $home/.Xdefaults
docs="$home/My documents"
printf 'Things to do\n\n- back up the photos to disc\n- new ink for the printer\n- ring about the phone line\n- tidy the shelf (again)\n' > "$docs/Things to do.txt"
printf 'Shopping\n\nprinter paper\nAA batteries\nlight bulbs, 60 watt\ntea\n' > "$docs/Shopping.txt"
printf 'Dear Sir or Madam,\n\nI would like a copy of last month'"'"'s bill, as the first one did not arrive.\n\nYours faithfully,\n' > "$docs/Letters/Phone bill.txt"
printf 'Dear all,\n\nThank you for the card. The garden is nearly finished and we hope to see you in the spring.\n\nBest wishes\n' > "$docs/Letters/Thank you.txt"
export TZ=UTC
find "$docs" $home/Desktop www -exec touch -h -d '2002-10-12 19:24' {} +
touch -d '2002-10-16 21:05' "$docs/Things to do.txt"
touch -d '2002-08-03 11:40' "$docs/Letters/Thank you.txt"
