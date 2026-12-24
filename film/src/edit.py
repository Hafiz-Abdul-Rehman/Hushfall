# edit.py <work folder> <wide|tall> <sound.wav> <out.mp4>: ten scenes, every cut on a beat of score.py, and the Mac's own night opening into the name
import sys, subprocess, score
work, form, sound, out = sys.argv[1:5]; tall = form == 'tall'; F = 30
at = [round(b * score.B * F) for b in score.CUT]; total = at[-1]                  # in frames
# which folder each scene is in, and how far into it we start
new, old = 'cutb', 'cut'; src = [(new, 0), (new, 0), (old, .137), (old, .586), (new, 0), (old, 1.419), (old, .2), (old, .7), (new, 0)]
cmd = ['ffmpeg', '-y', '-loglevel', 'error']
for i, (d, _) in enumerate(src): cmd += ['-i', f'{work}/{d}/{form}-{i + 1}.mp4']
cmd += ['-i', f'{work}/out/' + ('titletall.mkv' if tall else 'title.mkv'), '-i', sound]; g = ''; X, Y = 7, 3      # the dissolve: frames before the beat, frames after it
for i, (_, s) in enumerate(src): a = round(s * F); n = at[i + 1] - at[i] + (Y if i == 8 else 0); g += f'[{i}:v]trim=start_frame={a}:end_frame={a + n},setpts=PTS-STARTPTS,settb=1/30,format=yuv420p[v{i}];'
crop = 'crop=1266:2250,scale=1080:1920' if tall else 'crop=3600:2025,scale=1920:1080'; n = at[10] - at[9]
g += f'[9:v]trim=end_frame={n},setpts=PTS-STARTPTS,{crop}:flags=lanczos:out_color_matrix=bt709:out_range=tv,tpad=start={X}:start_mode=clone,vignette=PI/6.5,noise=c0s=3:c0f=t,settb=1/30,format=yuv420p,fade=out:s={n + X - 14}:n=14[t];'
g += f'[v8][t]xfade=transition=fade:duration={(X + Y) / F:.5f}:offset={(at[9] - at[8] - X) / F:.5f}[e];'
g += ''.join(f'[v{i}]' for i in range(8)) + '[e]concat=n=9:v=1:a=0,format=yuv420p[v]'
cmd += ['-filter_complex', g, '-map', '[v]', '-map', '10:a', '-t', f'{total / F:.4f}', '-r', '30', '-c:v', 'libx264', '-preset', 'medium', '-crf', '16', '-profile:v', 'high', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-c:a', 'aac', '-b:a', '256k', '-movflags', '+faststart', '-map_metadata', '-1', out]
subprocess.run(cmd, check=True); print(out, round(total / F, 2), 's', at)
