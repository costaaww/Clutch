# Junta os PNG renderizados pelo cena.py num WebM (VP9) com o FFmpeg interno do Blender.
# Uso: blender -b --factory-startup -P tools/loadingscreen/codificar.py -- <pasta_frames> <saida.webm> [crf]
import bpy, sys, os

argv = sys.argv[sys.argv.index('--') + 1:]
src, out = argv[0], argv[1]
crf = int(argv[2]) if len(argv) > 2 else 22
files = sorted(f for f in os.listdir(src) if f.lower().endswith('.png'))

scene = bpy.context.scene
scene.sequence_editor_create()
ed = scene.sequence_editor
strips = ed.strips if hasattr(ed, 'strips') else ed.sequences
st = strips.new_image('frames', os.path.join(src, files[0]), 1, 1)
for f in files[1:]:
    st.elements.append(f)

r = scene.render
r.fps = 30
r.resolution_x, r.resolution_y, r.resolution_percentage = 1920, 1080, 100
scene.frame_start, scene.frame_end = 1, len(files)
scene.view_settings.view_transform = 'Standard'
im = r.image_settings
im.media_type = 'VIDEO'
im.file_format = 'FFMPEG'
ff = r.ffmpeg
ff.format = 'WEBM'
ff.codec = 'WEBM'  # VP9
ff.audio_codec = 'NONE'
ff.constant_rate_factor = 'CUSTOM'
ff.custom_constant_rate_factor = crf
ff.ffmpeg_preset = 'BEST'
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
print('WEBM', out, os.path.getsize(out) if os.path.exists(out) else 'nao existe')

# Poster (primeiro frame em JPG) para o <video> mostrar logo algo enquanto o vídeo carrega.
img = bpy.data.images.load(os.path.join(src, files[0]))
scene.render.image_settings.media_type = 'IMAGE'
scene.render.image_settings.file_format = 'JPEG'
scene.render.image_settings.quality = 82
img.save_render(base + '.jpg', scene=scene)
print('JPG', base + '.jpg')
