#!/usr/bin/env python3
"""Build a private SacredBild world texture pack from the player's installation."""

import argparse
from concurrent.futures import ProcessPoolExecutor
import ctypes
import mmap
import os
from pathlib import Path
import re
import struct
import time
import zlib

import numpy as np

from texture_pack_build import build

accelerator = None


def load_accelerator(path):
    global accelerator
    if path:
        accelerator = ctypes.CDLL(str(path)).sacred_pack_upscale
        accelerator.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint, ctypes.c_void_p]
        accelerator.restype = ctypes.c_int


def upscale(rgba, width, height, scale):
    if accelerator is None:
        return build(rgba, scale)
    rgba = np.ascontiguousarray(rgba)
    result = np.empty((height * scale, width * scale, 4), dtype=np.uint8)
    if not accelerator(rgba.ctypes.data, width, height, scale, result.ctypes.data):
        raise ValueError(f'No se pudo reescalar la textura {width}×{height}')
    return result


def texture_names(game):
    names = set()
    for path in (game / 'PAK').iterdir():
        if path.name.lower() not in ('models.pak', 'models03.pak'):
            continue
        with path.open('rb') as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
            if data[:4] != b'MDL\x03':
                continue
            material = re.compile(rb'(?i)[a-z0-9_][a-z0-9_. -]{0,59}\.(?:tga|bmp|dds)(?=\x00)')
            names.update(match.group()[:32].upper() for match in material.finditer(data))
    return names


def model_texture(name, names):
    if name.startswith((b'GUI', b'UI', b'FONT', b'FX', b'MINIMAP', b'UPG', b'PARTICLE')):
        return False
    enemy = name.startswith((b'ORC_', b'WOLF', b'GOBLIN', b'GOB_', b'SKEL', b'DRAGON_', b'TROLL',
                             b'DEMON', b'ZOMBIE', b'GARGOYLE', b'SPIDER', b'GIGANT_SPIDER', b'KOBOLD'))
    return enemy or name in names or any(part in name for part in (b'_ARMS', b'_BODY', b'_ARMOUR', b'_HELMET'))


def world_entries(pak, names):
    with pak.open('rb') as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
        if len(data) < 0x100 or data[:4] != b'TEX\x03':
            raise ValueError(f'{pak.name} no es un archivo de texturas de Sacred')
        count, = struct.unpack_from('<I', data, 4)
        if 0x100 + count * 12 > len(data):
            raise ValueError(f'Índice incompleto en {pak.name}')
        for index in range(count):
            offset, length = struct.unpack_from('<II', data, 0x104 + 12 * index)
            if not length or offset + 0x50 + length > len(data):
                continue
            width, height, image_format = struct.unpack_from('<HHB', data, offset + 32)
            name = data[offset:offset + 32].split(b'\0', 1)[0].upper()
            model = model_texture(name, names)
            maximum = 512 if model else 256
            if (model or name.startswith((b'MIX', b'ISO', b'DOOR'))) and 16 <= min(width, height) <= max(width, height) <= maximum:
                if image_format in (4, 6):
                    yield pak, offset + 0x50, length, width, height, image_format, model


def raw_pixels(entry):
    pak, offset, length, width, height, image_format, _ = entry
    with pak.open('rb') as stream:
        stream.seek(offset)
        stored = stream.read(length)
    expected = width * height * (2 if image_format == 4 else 4)
    if image_format == 4:
        decoder = zlib.decompressobj()
        pixels = decoder.decompress(stored, expected + 1)
        if not decoder.eof:
            raise ValueError(f'Textura comprimida incompleta en {pak.name} en {offset}')
    else:
        pixels = stored
    if len(pixels) != expected:
        raise ValueError(f'Tamaño de textura inesperado en {pak.name} en {offset}')
    return pixels


def texture_key(pixels, width, height, image_format):
    header = struct.pack('<III', width, height, image_format)
    crc = zlib.crc32(pixels, zlib.crc32(header))
    adler = zlib.adler32(pixels, zlib.adler32(header))
    return f'{crc:08x}{adler:08x}'


def write_texture(job):
    entry, output, scale = job
    width, height, image_format, model = entry[3:]
    pixels = raw_pixels(entry)
    key = texture_key(pixels, width, height, image_format)
    target = output / f'{key}.bgraz'
    if target.is_file():
        return key, model
    if image_format == 4:
        words = np.frombuffer(pixels, '<u2').reshape(height, width)
        rgba = np.stack([(words >> shift) & 15 for shift in (8, 4, 0, 12)], axis=-1).astype(np.uint8) * 17
    else:
        bgra = np.frombuffer(pixels, np.uint8).reshape(height, width, 4)
        rgba = bgra[..., [2, 1, 0, 3]]
    improved = np.ascontiguousarray(upscale(rgba, width, height, scale)[..., [2, 1, 0, 3]]).tobytes()
    temporary = output / f'{key}.{os.getpid()}.tmp'
    try:
        temporary.write_bytes(zlib.compress(improved, 2))
        for attempt in range(5):
            try:
                temporary.replace(target)
                break
            except PermissionError:
                if target.is_file():
                    break
                if attempt == 4:
                    raise
                time.sleep(0.04 * (attempt + 1))
    finally:
        temporary.unlink(missing_ok=True)
    return key, model


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game', required=True, type=Path)
    parser.add_argument('--out', required=True, type=Path)
    parser.add_argument('--scale', type=int, choices=(2, 4), default=2)
    parser.add_argument('--jobs', type=int, choices=range(1, 17), default=min(8, os.cpu_count() or 1))
    parser.add_argument('--accelerator', type=Path, help=argparse.SUPPRESS)
    args = parser.parse_args()
    paks = [p for p in (args.game / 'PAK').iterdir() if p.name.lower() in ('texture.pak', 'texture03.pak')]
    if not any(p.name.lower() == 'texture.pak' for p in paks):
        parser.error('La carpeta del juego debe contener PAK/texture.pak')
    names = texture_names(args.game)
    entries = [entry for pak in sorted(paks) for entry in world_entries(pak, names)]
    if not entries:
        parser.error('La copia del juego no contiene texturas de terreno y objetos compatibles')
    args.out.mkdir(parents=True, exist_ok=True)
    marker = args.out / 'scale.txt'
    if not marker.exists():
        if any(args.out.glob('*.bgraz')):
            parser.error('Elige una carpeta nueva para generar el pack')
        try:
            with marker.open('x', encoding='ascii') as stream:
                stream.write(f'{args.scale}\n')
        except FileExistsError:
            pass
    if marker.read_text(encoding='ascii').strip() != str(args.scale):
        parser.error('Elige otra carpeta para generar texturas con una escala distinta')
    print(f'Procesando {len(entries)} texturas de terreno y objetos a {args.scale}×', flush=True)
    keys = set()
    models = set()
    extension = args.accelerator.resolve(strict=True) if args.accelerator else None
    with ProcessPoolExecutor(max_workers=args.jobs, initializer=load_accelerator, initargs=(extension,)) as executor:
        jobs = ((entry, args.out, args.scale) for entry in entries)
        for done, (key, model) in enumerate(executor.map(write_texture, jobs, chunksize=12), 1):
            keys.add(key)
            if model:
                models.add(key)
            if done % 1000 == 0:
                print(f'{done}/{len(entries)}', flush=True)
    for filename, lines in (('model-index.txt', sorted(models)),
                            ('texture-index.txt', [f'sacred-world-textures 1 {args.scale}', *sorted(keys)])):
        index = args.out / filename
        temporary = index.with_suffix(f'.{os.getpid()}.tmp')
        temporary.write_text('\n'.join(lines) + '\n', encoding='ascii')
        temporary.replace(index)
    print(f'{len(keys)} texturas listas en {args.out}. {len(models)} son materiales de modelos.', flush=True)


if __name__ == '__main__':
    main()
