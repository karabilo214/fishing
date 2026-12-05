"""Find CC0 photo candidates on iNaturalist and prepare reviewed cutouts."""

import argparse
import json
import re
import time
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import Request, urlopen


def candidates(name):
    query = urlencode({
        'taxon_name': name,
        'photo_license': 'cc0',
        'quality_grade': 'research',
        'per_page': 30,
        'order_by': 'votes',
    })
    request = Request(
        'https://api.inaturalist.org/v1/observations?' + query,
        headers={'User-Agent': 'FishTactix photo catalogue (https://fishtactix.com)'},
    )
    with urlopen(request, timeout=20) as response:
        for observation in json.load(response)['results']:
            if (observation.get('taxon') or {}).get('name') != name:
                continue
            for photo in observation['photos']:
                if photo['license_code'] == 'cc0' and photo.get('url'):
                    yield {
                        'scientific_name': name,
                        'source': f"https://www.inaturalist.org/photos/{photo['id']}",
                        'image': re.sub(r'/square\.', '/large.', photo['url']),
                        'credit': photo['attribution'],
                        'license': 'CC0 1.0',
                    }


def cut(source, box, mirror, angle):
    import cv2
    import numpy as np
    from PIL import Image, ImageOps

    with Image.open(source) as original:
        photo = ImageOps.exif_transpose(original).convert('RGBA')
    photo.thumbnail((850, 850), Image.Resampling.LANCZOS)
    if photo.getchannel('A').getextrema() == (255, 255):
        if box is None:
            raise ValueError('Provide --box around the whole fish on an opaque photo.')
        width, height = photo.size
        x0, y0, x1, y1 = (int(value * size) for value, size in zip(
            box, (width, height, width, height), strict=True,
        ))
        mask = np.zeros((height, width), np.uint8)
        cv2.setRNGSeed(19)
        cv2.grabCut(
            np.asarray(photo.convert('RGB')), mask, (x0, y0, x1 - x0, y1 - y0),
            None, None, 5, cv2.GC_INIT_WITH_RECT,
        )
        foreground = np.uint8((mask == cv2.GC_FGD) | (mask == cv2.GC_PR_FGD))
        count, labels, stats, _ = cv2.connectedComponentsWithStats(foreground)
        if count < 2:
            raise ValueError('The selected area did not produce a fish outline.')
        component = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
        alpha = cv2.GaussianBlur(np.uint8(labels == component) * 255, (3, 3), 0.55)
        photo.putalpha(Image.fromarray(alpha))
    photo = photo.crop(photo.getbbox())
    if angle:
        photo = photo.rotate(angle, expand=True)
    if mirror:
        photo = ImageOps.mirror(photo)
    photo.thumbnail((648, 432), Image.Resampling.LANCZOS)
    return ImageOps.expand(photo, border=5, fill=(0, 0, 0, 0))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subcommands = parser.add_subparsers(dest='command', required=True)
    search = subcommands.add_parser('search', help='List candidates for review.')
    search.add_argument('names', nargs='+', help='Quoted scientific species names.')
    prepare = subcommands.add_parser('cut', help='Prepare a reviewed photograph.')
    prepare.add_argument('input', type=Path)
    prepare.add_argument('output', type=Path)
    prepare.add_argument('--box', type=float, nargs=4, metavar=('LEFT', 'TOP', 'RIGHT', 'BOTTOM'))
    prepare.add_argument('--mirror', action='store_true')
    prepare.add_argument('--rotate', type=int, choices=(0, 90, 180, 270), default=0)
    args = parser.parse_args()
    if args.command == 'search':
        for index, name in enumerate(args.names):
            if index:
                time.sleep(1.1)
            for candidate in candidates(name):
                print(json.dumps(candidate, ensure_ascii=False))
    else:
        box = args.box
        if box is not None and not (0 < box[0] < box[2] < 1 and 0 < box[1] < box[3] < 1):
            parser.error('--box requires increasing coordinates strictly between 0 and 1.')
        cut(args.input, box, args.mirror, args.rotate).save(args.output, format='PNG', optimize=True)


if __name__ == '__main__':
    main()
