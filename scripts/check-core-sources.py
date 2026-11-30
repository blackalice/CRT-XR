"""Verify every shipped core binary against its recorded source build inputs."""
from pathlib import Path
import hashlib,json,sys
ROOT=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
cores=ROOT/'cores'
record=json.loads((cores/'core-builds.json').read_text(encoding='utf-8'))
# Desktop releases only: records for other platforms' cores live beside them.
builds=[b for b in record['builds'] if b['platform'] in ('linux','windows')]
expected={(c,p) for c in ['snes9x','nestopia','genesis_plus_gx','gambatte','mgba','mednafen_pce_fast','mednafen_lynx','mednafen_ngp','stella','vecx','pcsx_rearmed','mupen64plus_next','flycast','fbneo'] for p in ['linux','windows']}
# MAME is Linux-only so far (its Windows build isn't made yet).
expected|={('mame','linux')}
assert {(b['core'],b['platform']) for b in builds}==expected and len(builds)==len(expected),'Incomplete core build evidence'
evidence=ROOT/'third_party/cores/release-builds.json'
if evidence.exists():
 assert [b for b in json.loads(evidence.read_text(encoding='utf-8'))['builds'] if b['platform'] in ('linux','windows')]==builds,'Source-only rebuild evidence is stale'
# In a release, a core's source and patches sit in the plugin that ships it, not in cores/.
def located(relative):
 if (cores/relative).exists(): return cores/relative,cores
 for plugin in sorted((ROOT/'plugins').glob('*/')):
  if (plugin/relative).exists(): return plugin/relative,plugin
 return cores/relative,cores
for b in builds:
 binary=cores/(b['core']+'_libretro.'+('so' if b['platform']=='linux' else 'dll'))
 # An exported platform folder has only that platform's binaries.
 if binary.exists():
  assert b['origin']=='Local source build'
  assert hashlib.sha256(binary.read_bytes()).hexdigest()==b['binary_sha256'],str(binary)
 source,base=located(b['source_archive'])
 assert source.resolve().is_relative_to(base.resolve())
 assert hashlib.sha256(source.read_bytes()).hexdigest()==b['source_sha256'],str(source)
 for patch in b.get('patches',[]):
  path,base=located(patch['path'])
  assert path.resolve().is_relative_to(base.resolve())
  assert hashlib.sha256(path.read_bytes()).hexdigest()==patch['sha256'],str(path)
 assert b['compiler'] and b['cxx_compiler'] and b['make_arguments'] and b['source_commit']
for name in ['Snes9x-LICENSE.txt','Genesis-Plus-GX-LICENSE.txt','libchdr-LICENSE.txt','LZMA-SDK-LICENSE.txt','zstd-LICENSE.txt','zlib-LICENSE.txt','Nestopia-LICENSE.txt','Gambatte-LICENSE.txt','mGBA-LICENSE.txt','Beetle-PCE-FAST-LICENSE.txt','Beetle-LYNX-LICENSE.txt','Beetle-NGP-LICENSE.txt','Stella-LICENSE.txt','Vecx-LICENSE.md','PCSX-ReARMed-LICENSE.txt','Lightrec-LICENSE.txt','GNU-Lightning-LICENSE.txt','GNU-Lightning-GPL-3.0-LICENSE.txt','PCSX-ReARMed-libchdr-LICENSE.txt','PCSX-ReARMed-LZMA-LICENSE.txt','mman-win32-LICENSE.md','Mupen64Plus-Next-LICENSE.txt','Mupen64Plus-core-LICENSE.txt','Mupen64Plus-RSP-HLE-LICENSE.txt','GLideN64-LICENSE.txt','GLideN64-gles2n64-LICENSE.txt','GLideN64-GlideHQ-LICENSE.txt','GLideN64-Glow-LICENSE.txt','GLideN64-GLSL-FXAA-LICENSE.md','GLideN64-readerwriterqueue-LICENSE.md','libretro-header-LICENSE.txt','Flycast-LICENSE.txt','Flycast-libchdr-LICENSE.txt','Flycast-Asio-LICENSE.txt','Flycast-Xbyak-LICENSE.txt','Flycast-tinygettext-LICENSE.txt','FBNeo-LICENSE.txt','MAME-COPYING.txt','MAME-GPL-2.0.txt','MAME-BSD-3-Clause.txt']:
 assert (cores/name).is_file(),name
# Emulator plugins carry their own core and records (scripts/stage-plugin-cores.py).
# A plugin's record is one of cores/core-builds.json's, or a core's own test-build record
# (dolphin-test-build.json...); "binary" says which file in the plugin it is for.
known=list(record['builds'])
for named in sorted(cores.glob('*-test-build.json')):
 data=json.loads(named.read_text(encoding='utf-8'))
 known+=data.get('builds',[data]) if isinstance(data,dict) else data
for plugin_record in sorted((ROOT/'plugins').glob('*/core-builds.json')):
 folder=plugin_record.parent
 for b in json.loads(plugin_record.read_text(encoding='utf-8'))['builds']:
  assert {k:v for k,v in b.items() if k!='binary'} in known,f'{plugin_record}: a build record matches none in cores/'
  binary=folder/b.get('binary',b['core']+'_libretro.'+('so' if b['platform']=='linux' else 'dll'))
  assert binary.is_file() and hashlib.sha256(binary.read_bytes()).hexdigest()==b['binary_sha256'],str(binary)
  source=folder/b['source_archive']
  assert source.resolve().is_relative_to(folder.resolve()) and hashlib.sha256(source.read_bytes()).hexdigest()==b['source_sha256'],str(source)
  for patch in b.get('patches',[]):
   assert hashlib.sha256((folder/patch['path']).read_bytes()).hexdigest()==patch['sha256'],str(folder/patch['path'])
print('Recorded core binaries, every source-build record and complete core source archive hashes verified.')
