"""Bundle license text for the actual fetched native dependencies."""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
roots=[ROOT/'vendor/tp-play/LICENSES',ROOT/'vendor/tp-play/third-party',ROOT/'.build/sources',ROOT/'.build/iphoneos/cmake/_deps']
names={'license','license.txt','license.md','copying','copying.txt','copyright','notice','notice.txt','agpl-3.0-only-openssl.txt'}
parts=[]
seen=set()
for root in roots:
 for path in sorted(root.rglob('*')):
  if not path.is_file() or '.git' in path.parts or path.name.lower() not in names:continue
  if len(path.relative_to(root).parts)>4:continue
  text=path.read_text(encoding='utf-8',errors='replace')
  if text in seen:continue
  seen.add(text);parts.append(str(path.relative_to(ROOT))+'\n'+'='*72+'\n'+text)
(ROOT/'Resources/ThirdPartyNotices.txt').write_text('\n\n'.join(parts),encoding='utf-8')
