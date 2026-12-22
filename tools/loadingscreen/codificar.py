# Junta os PNG renderizados pelo cena.py num WebM com o FFmpeg interno do Blender,
# e guarda o primeiro frame em JPG (poster).
# Uso: blender -b --factory-startup -P tools/loadingscreen/codificar.py -- <pasta_frames> <saida.webm> [inicio fim] [crf] [AV1|VP9]
#   intro: ... -- frames intro.webm 1 90      loop: ... -- frames loop.webm 91 330
# Nota: o VP9 do FFmpeg do Blender 5.3 deixa por vezes um risco azul pequeno nalguns frames (só se vê
# ampliado); o AV1 sai limpo, mas a página usa VP9 por ser o formato mais seguro no CEF do FiveM.
import bpy, sys, os

argv = sys.argv[sys.argv.index('--') + 1:]
src, out = argv[0], argv[1]
f0 = int(argv[2]) if len(argv) > 2 else 1
f1 = int(argv[3]) if len(argv) > 3 else 10 ** 9
crf = int(argv[4]) if len(argv) > 4 else 10
codec = (argv[5] if len(argv) > 5 else 'VP9').upper()
files = sorted(f for f in os.listdir(src) if f.lower().endswith('.png') and f[:-4].isdigit() and f0 <= int(f[:-4]) <= f1)

scene = bpy.context.scene
scene.sequence_editor_create()
ed = scene.sequence_editor
strips = ed.strips if hasattr(ed, 'strips') else ed.sequences
st = strips.new_image('frames', os.path.join(src, files[0]), 1, 1)
for f in files[1:]:
    st.elements.append(f)

r = scene.render
r.fps = 30
first = bpy.data.images.load(os.path.join(src, files[0]))
r.resolution_x, r.resolution_y = first.size
r.resolution_percentage = 100
scene.frame_start, scene.frame_end = 1, len(files)
scene.view_settings.view_transform = 'Standard'
im = r.image_settings
im.media_type = 'VIDEO'
im.file_format = 'FFMPEG'
ff = r.ffmpeg
ff.format = 'WEBM'
ff.codec = 'AV1' if codec == 'AV1' else 'WEBM'  # 'WEBM' = VP9
ff.audio_codec = 'NONE'
if crf > 0:
    ff.constant_rate_factor = 'CUSTOM'
    ff.custom_constant_rate_factor = crf
else:  # crf 0 = débito fixo (~12 Mbps)
    ff.constant_rate_factor = 'NONE'
    ff.video_bitrate = 12000
    ff.maxrate = 16000
    ff.buffersize = 4000
ff.ffmpeg_preset = 'GOOD'
ff.gopsize = 30
r.use_sequencer = True
r.filepath = out
bpy.ops.render.render(animation=True)

# O Blender junta o intervalo de frames ao nome (p.ex. saida0001-0240.webm): renomeia para o nome pedido.
base, ext = os.path.splitext(out)
d = os.path.dirname(out) or '.'
for f in os.listdir(d):
    if f.startswith(os.path.basename(base)) and f.endswith(ext) and os.path.join(d, f) != out:
        os.replace(os.path.join(d, f), out)
print('WEBM', out, len(files), 'frames', os.path.getsize(out) if os.path.exists(out) else 'nao existe')

scene.render.image_settings.media_type = 'IMAGE'
scene.render.image_settings.file_format = 'JPEG'
scene.render.image_settings.quality = 85
first.save_render(base + '.jpg', scene=scene)
print('JPG', base + '.jpg')
