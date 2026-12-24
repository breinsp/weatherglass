# How it works

## Clouds

Five passes run before transparent objects are drawn (`weatherglass_effect.gd`):

1. **Shadow map** (`shadow.glsl`): 256 × 256 texels over 24 km around the camera. Each holds how much sunlight gets
   through the clouds above it.
2. **March** (`march.glsl`): at half the resolution, walk along each ray through the cloud layer. Long steps look
   for clouds, short ones go through them. At each point inside, a few more steps towards the sun find how deep in
   the cloud it lies. Light that is scattered more than once is approximated by three terms that reach deeper each time.
3. **Average** (`temporal.glsl`): each frame starts its steps at another place, and this mixes it with the frames
   before, moved to where the clouds are now.
4. **God rays** (`rays.glsl`): at a quarter of the resolution, two numbers for each ray. One is how much of the air on it
   the sun reaches, from up to 40 looks into the shadow map. The other is how free the way to the sun is, from as many
   looks at the depth buffer and the clouds between this pixel and the sun. Both are mixed with the frames before.
5. **Picture** (`composite.glsl`): at full resolution. Clouds, shadows, fog and god rays only take light away or add some, so
   it is one draw with blending. That is why it works with MSAA, and why rain is drawn on top of clouds.

`clouds.glslinc` says what a cloud is. A weather map says where clouds are and how tall they grow, a 3D noise gives
them billows, and a finer one tears their edges. Close to the camera the finer one is used a second time, smaller. All three textures are baked on the GPU at the first frame.

Thick parts of a cloud get less light from the sky than the wisps around them. That is a guess from the density at
the point itself, not a measurement, but it costs nothing and shows the billows in the shade.

The god rays are stronger than real ones: the air counts as five times as thick, or nobody would see them on a clear day.
Shaded air also glows less, which is what makes the light next to it stand out.

The layer curves down to the horizon like the earth's. The curve is worked out relative to the camera, because
a radius of 6360 km does not leave enough precision in 32 bits.

## Sky and light

`sky.gdshader` adds up the light that air and haze scatter along a view ray, for ten points. How much air lies
between a point and the sun comes from Schüler's approximation of the Chapman function. A small constant stands in
for light that is scattered more than once, and a part of what the air takes out of the sunlight is put back, or the
horizon would be pink at noon. The sky knows how high the camera is, in steps of 100 m.

After sunset a bluish glow stands in for light that the high air passes on. Cloud shadows fade as the sky takes over
from the sun.

`weatherglass_atmosphere.gd` is the same model in GDScript. It gives the colors of the sun, the clouds' surroundings
and the fog, so that they fit the sky. It is worked out again only when the sun or the weather has changed.

One light is both sun and moon. It changes over in twilight, when neither shines. When the sun is low everything
is made brighter, as eyes would, and the moon is far brighter than the real one.

## Rain and snow

`precipitation.gdshader` moves nothing from frame to frame. Every drop gets its place from its number and from how far
all have fallen, in a box around the camera that wraps around. Forty rays per physics frame keep a height map of
roofs around the camera, and drops below it are not drawn.

## Sound

`tools/sounds.py` works out every sound; nothing is recorded.

**Rain** is three loops: noise shaped like distant rain, with thousands of single drops on top. The harder it rains, the more
the one with audible drops gives way to one where they run into a roar. The third is a roof from below. The height map
that keeps rain out of houses also says how much of what is above the camera is roof, and that fades between
outside and inside (`weatherglass_sound.gd`).

**Thunder** starts from a crooked channel, up from the ground and then for kilometers through the cloud, in pieces of 4 m.
Each piece sends out a short pressure wave. The ear gets all of them, each as late, as weak and as dull as its distance
makes it. Pieces that lie across the line of hearing arrive together and make a clap, the others follow one by one and
make the rumble. Echoes are noise that fades. There are nine sounds, three each for 350 m, 1800 m and 5000 m.
Loud parts are turned down and low ones too, or small speakers would play only the first clap.
