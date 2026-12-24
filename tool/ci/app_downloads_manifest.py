"""Writes downloads/manifest.json for the homepage's Download section.

Platforms built in this run point at their new file. Platforms that were not
built (for example the Mac runner was unavailable) keep the entry from the
live manifest, so a partial run never removes a working download.
"""
import argparse
import datetime
import json
import os

FILES = {
    'windows': ('uvilo-windows-x64.zip', 'Download for Windows', 'ZIP with uvilo.exe'),
    'android': ('uvilo-android.apk', 'Download APK', 'APK file'),
    'macos': ('uvilo-macos.zip', 'Download for Mac', 'ZIP with Uvilo.app'),
    'linux': ('uvilo-linux-x64.tar.gz', 'Download for Linux', 'x64 tar.gz'),
}
IOS_PREFIXES = ('https://apps.apple.com/', 'https://testflight.apple.com/')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--dir', required=True)
    parser.add_argument('--previous', default='')
    parser.add_argument('--version', required=True)
    parser.add_argument('--build', required=True)
    parser.add_argument('--ios-url', default='')
    args = parser.parse_args()

    platforms = {}
    try:
        with open(args.previous, encoding='utf-8') as handle:
            previous = json.load(handle).get('platforms', {})
        if isinstance(previous, dict):
            platforms.update({k: v for k, v in previous.items() if k in (*FILES, 'ios') and isinstance(v, dict)})
    except (OSError, ValueError, AttributeError):
        pass

    for platform, (name, label, note) in FILES.items():
        path = os.path.join(args.dir, name)
        if not os.path.isfile(path):
            continue
        platforms[platform] = {
            'url': f'{name}?v={args.build}',
            'file': True,
            'label': label,
            'note': note,
            'size': os.path.getsize(path),
            'version': args.version,
        }

    ios_url = args.ios_url.strip()
    if ios_url:
        if not ios_url.startswith(IOS_PREFIXES):
            raise SystemExit(f'ios_url must start with one of {IOS_PREFIXES}')
        testflight = ios_url.startswith(IOS_PREFIXES[1])
        platforms['ios'] = {
            'url': ios_url,
            'label': 'Join the TestFlight beta' if testflight else 'Get it on the App Store',
            'note': 'TestFlight beta' if testflight else 'App Store',
            'version': args.version,
        }

    manifest = {
        'version': args.version,
        'build': args.build,
        'published': datetime.date.today().isoformat(),
        'platforms': platforms,
    }
    with open(os.path.join(args.dir, 'manifest.json'), 'w', encoding='utf-8') as handle:
        json.dump(manifest, handle, indent=2)
        handle.write('\n')


if __name__ == '__main__':
    main()
