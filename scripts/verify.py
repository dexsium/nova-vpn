"""Inspect a downloaded unsigned IPA without extracting private files."""
import hashlib
import pathlib
import plistlib
import struct
import sys
import zipfile

path = pathlib.Path(sys.argv[1])
app = 'Payload/NovaVPN.app/'
ext = app + 'PlugIns/PacketTunnel.appex/'
with zipfile.ZipFile(path) as ipa:
    names = ipa.namelist()
    assert len(names) == len(set(names))
    assert ipa.testzip() is None
    assert all(n.startswith("Payload/") and ".." not in n.split("/") for n in names)
    assert not any('_CodeSignature/' in n or n.endswith('.mobileprovision') for n in names)
    assert app + "Frameworks/" in names
    versions = set()
    for prefix, name in [(app, 'NovaVPN'), (ext, 'PacketTunnel')]:
        info = plistlib.loads(ipa.read(prefix+'Info.plist'))
        versions.add((info['CFBundleShortVersionString'],info['CFBundleVersion']))
        assert info['CFBundleExecutable'] == name
        assert info['CFBundleSupportedPlatforms'] == ['iPhoneOS']
        if name == 'NovaVPN' and int(info['CFBundleVersion']) >= 2:
            orientations = 'UISupportedInterfaceOrientations'
            assert info[orientations] == ['UIInterfaceOrientationPortrait']
            assert all(value == info[orientations] for key, value in info.items()
                       if key.startswith(orientations + '~'))
            print('Portrait only')
        if name == 'NovaVPN' and tuple(map(int,info['CFBundleShortVersionString'].split('.'))) >= (1,19,0):
            assert 'fetch' in info['UIBackgroundModes']
            assert 'io.github.dexsium.novavpn.support' in info['BGTaskSchedulerPermittedIdentifiers']
            assert info.get('NSFaceIDUsageDescription') and info.get('NSCameraUsageDescription')
        rights = ipa.read(prefix+name+'.entitlements')
        assert plistlib.loads(rights) == plistlib.loads((pathlib.Path(__file__).resolve().parents[1]/'ios'/(name+'.entitlements')).read_bytes())
        if name == 'NovaVPN' and tuple(map(int,info['CFBundleShortVersionString'].split('.'))) >= (1,19,0):
            assert plistlib.loads(rights).get('aps-environment') == 'production'
        assert 'packet-tunnel-provider' in plistlib.loads(rights)['com.apple.developer.networking.networkextension']
        data = ipa.read(prefix+name)
        magic,cpu,_,kind,ncmds = struct.unpack_from('<5I',data)
        assert magic == 0xfeedfacf and cpu == 0x0100000c and kind == 2
        offset = 32
        for _ in range(ncmds):
            cmd,size = struct.unpack_from('<II',data,offset)
            assert cmd != 0x1d and size >= 8, 'signature or bad load command'
            offset += size
        if name == 'PacketTunnel':
            assert info['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.networkextension.packet-tunnel'
            assert info['NSExtension']['NSExtensionPrincipalClass'].endswith('.PacketTunnelProvider')
            assert len(data) > 5000000 and b'github.com/xtls/xray-core' in data
        print(name,info['CFBundleIdentifier'],len(data),'arm64 unsigned')
    assert len(versions) == 1
    version,build = versions.pop()
    assert path.name == f'NovaVPN-v{version}-b{int(build):03}.ipa'
    print(path.name,path.stat().st_size,hashlib.sha256(path.read_bytes()).hexdigest())
