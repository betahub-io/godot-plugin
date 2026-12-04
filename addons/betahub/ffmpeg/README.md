# ffmpeg

`windows/bh_ffmpeg.exe` is FFmpeg 6.1.1, the "essentials" build from https://www.gyan.dev/ffmpeg/builds/ (the
same file the BetaHub Unreal plugin ships). It is configured with `--enable-gpl --enable-version3`, so it is
licensed under the GNU General Public License, version 3: https://www.gnu.org/licenses/gpl-3.0.html. Its
source is at https://github.com/FFmpeg/FFmpeg/tree/n6.1.1; the build's configuration is printed by
`bh_ffmpeg.exe -version`.

The addon runs it as a separate program to record gameplay video; the addon's own code is MIT (`LICENSE.txt`).
Exporting a Windows game copies it next to the game's executable. Delete it, or this folder, to ship a game
without gameplay recording: the report form then offers screenshots and logs only.
