#!/usr/bin/env python3
"""Minimal dependency-free PNG resizer and compositor.

The container has no ImageMagick, Pillow or ffmpeg, so icon generation uses
only the Python standard library. The tool supports the PNG subset used by the
Signal icon sources: 8-bit grayscale, RGB, grayscale+alpha, RGBA and paletted
images, non-interlaced. Resizing is area-average (box) when shrinking and
bilinear when enlarging; alpha is handled premultiplied to avoid dark halos.

Usage:
    python3 tool/resize_png.py info IMAGE...
    python3 tool/resize_png.py resize INPUT OUTPUT WIDTH HEIGHT [options]
    python3 tool/resize_png.py composite BASE OVERLAY OUTPUT [options]

Options:
    --filter auto|nearest|bilinear|box   Resampling filter (default auto).
    --rgb                                Write an opaque RGB PNG (drop alpha).
    --rgba                               Write an RGBA PNG (default: RGBA when
                                         the source has transparency, else RGB).
"""

from __future__ import annotations

import argparse
import math
import struct
import sys
import zlib
from dataclasses import dataclass

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"

_CHANNELS_BY_COLOR_TYPE = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


@dataclass
class Image:
    """Decoded image as 8-bit RGBA pixels."""

    width: int
    height: int
    pixels: bytearray
    color_type: int
    has_transparency: bool


def _read_chunks(path: str) -> tuple[int, int, int, int, int, bytes | None, bytes | None, bytes]:
    """Reads the IHDR fields and the IDAT/PLTE/tRNS payloads of a PNG file."""
    with open(path, "rb") as handle:
        if handle.read(8) != PNG_SIGNATURE:
            raise ValueError(f"{path}: not a PNG file")
        width = height = bit_depth = color_type = interlace = None
        palette = transparency = None
        idat = bytearray()
        while True:
            header = handle.read(8)
            if len(header) != 8:
                raise ValueError(f"{path}: truncated PNG chunk header")
            length, chunk_type = struct.unpack(">I4s", header)
            data = handle.read(length)
            if len(data) != length:
                raise ValueError(f"{path}: truncated PNG chunk")
            handle.read(4)  # CRC
            if chunk_type == b"IHDR":
                width, height, bit_depth, color_type, _compression, _filter, interlace = struct.unpack(
                    ">IIBBBBB", data
                )
            elif chunk_type == b"IDAT":
                idat.extend(data)
            elif chunk_type == b"PLTE":
                palette = data
            elif chunk_type == b"tRNS":
                transparency = data
            elif chunk_type == b"IEND":
                break
        if width is None:
            raise ValueError(f"{path}: missing IHDR")
        return width, height, bit_depth, color_type, interlace, palette, transparency, bytes(idat)


def _unfilter(raw: bytes, width: int, stride: int, height: int, bpp: int) -> bytearray:
    """Reverses the per-row PNG filters (None, Sub, Up, Average, Paeth)."""
    output = bytearray(stride * height)
    previous = bytearray(stride)
    position = 0
    for row in range(height):
        filter_type = raw[position]
        position += 1
        line = bytearray(raw[position : position + stride])
        position += stride
        if filter_type == 0:
            pass
        elif filter_type == 1:
            for index in range(bpp, stride):
                line[index] = (line[index] + line[index - bpp]) & 0xFF
        elif filter_type == 2:
            for index in range(stride):
                line[index] = (line[index] + previous[index]) & 0xFF
        elif filter_type == 3:
            for index in range(stride):
                left = line[index - bpp] if index >= bpp else 0
                line[index] = (line[index] + ((left + previous[index]) >> 1)) & 0xFF
        elif filter_type == 4:
            for index in range(stride):
                left = line[index - bpp] if index >= bpp else 0
                above = previous[index]
                upper_left = previous[index - bpp] if index >= bpp else 0
                estimate = left + above - upper_left
                pa = abs(estimate - left)
                pb = abs(estimate - above)
                pc = abs(estimate - upper_left)
                predictor = left if (pa <= pb and pa <= pc) else (above if pb <= pc else upper_left)
                line[index] = (line[index] + predictor) & 0xFF
        else:
            raise ValueError(f"unsupported PNG filter type {filter_type}")
        output[row * stride : (row + 1) * stride] = line
        previous = line
    return output


def load_png(path: str) -> Image:
    """Decodes a supported PNG file into 8-bit RGBA pixels."""
    width, height, bit_depth, color_type, interlace, palette, transparency, idat = _read_chunks(path)
    if bit_depth != 8:
        raise ValueError(f"{path}: only 8-bit PNGs are supported (got {bit_depth})")
    if interlace != 0:
        raise ValueError(f"{path}: interlaced PNGs are not supported")
    channels = _CHANNELS_BY_COLOR_TYPE.get(color_type)
    if channels is None:
        raise ValueError(f"{path}: unsupported color type {color_type}")
    stride = width * channels
    decoded = _unfilter(zlib.decompress(idat), width, stride, height, channels)
    pixels = bytearray(width * height * 4)
    if color_type == 6:  # RGBA
        pixels[:] = decoded
    elif color_type == 2:  # RGB
        for index in range(width * height):
            source = index * 3
            target = index * 4
            pixels[target : target + 3] = decoded[source : source + 3]
            pixels[target + 3] = 255
    elif color_type == 0:  # grayscale
        for index in range(width * height):
            value = decoded[index]
            target = index * 4
            pixels[target] = pixels[target + 1] = pixels[target + 2] = value
            pixels[target + 3] = 255
    elif color_type == 4:  # grayscale + alpha
        for index in range(width * height):
            value = decoded[index * 2]
            target = index * 4
            pixels[target] = pixels[target + 1] = pixels[target + 2] = value
            pixels[target + 3] = decoded[index * 2 + 1]
    else:  # palette
        if palette is None:
            raise ValueError(f"{path}: paletted PNG without PLTE")
        alpha_table = transparency or b""
        for index in range(width * height):
            entry = decoded[index]
            target = index * 4
            pixels[target : target + 3] = palette[entry * 3 : entry * 3 + 3]
            pixels[target + 3] = alpha_table[entry] if entry < len(alpha_table) else 255
    # Verify whether any pixel is actually transparent, not just that an alpha
    # channel exists: opaque RGBA sources can be written as smaller RGB PNGs.
    has_transparency = any(value != 255 for value in pixels[3::4])
    return Image(width=width, height=height, pixels=pixels, color_type=color_type, has_transparency=has_transparency)


def _write_chunk(handle, chunk_type: bytes, data: bytes) -> None:
    handle.write(struct.pack(">I", len(data)))
    handle.write(chunk_type)
    handle.write(data)
    handle.write(struct.pack(">I", zlib.crc32(chunk_type + data) & 0xFFFFFFFF))


def save_png(path: str, image: Image, *, alpha: bool) -> None:
    """Encodes RGBA pixel data as an 8-bit PNG, optionally dropping alpha."""
    width, height = image.width, image.height
    rows = bytearray()
    pixels = image.pixels
    for row in range(height):
        rows.append(0)  # no per-row filter
        start = row * width * 4
        if alpha:
            rows.extend(pixels[start : start + width * 4])
        else:
            for column in range(width):
                offset = start + column * 4
                rows.extend(pixels[offset : offset + 3])
    color_type = 6 if alpha else 2
    with open(path, "wb") as handle:
        handle.write(PNG_SIGNATURE)
        _write_chunk(handle, b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0))
        _write_chunk(handle, b"IDAT", zlib.compress(bytes(rows), 9))
        _write_chunk(handle, b"IEND", b"")


def _clamp_byte(value: float) -> int:
    if value <= 0:
        return 0
    if value >= 255:
        return 255
    return int(value + 0.5)


def _resize_nearest(image: Image, width: int, height: int) -> Image:
    source = image.pixels
    source_width, source_height = image.width, image.height
    output = bytearray(width * height * 4)
    for y in range(height):
        source_y = min(source_height - 1, (y * source_height) // height)
        for x in range(width):
            source_x = min(source_width - 1, (x * source_width) // width)
            source_index = (source_y * source_width + source_x) * 4
            target_index = (y * width + x) * 4
            output[target_index : target_index + 4] = source[source_index : source_index + 4]
    return Image(width, height, output, 6, image.has_transparency)


def _resize_box(image: Image, width: int, height: int) -> Image:
    source = image.pixels
    source_width, source_height = image.width, image.height
    output = bytearray(width * height * 4)
    for y in range(height):
        source_y0 = y * source_height / height
        source_y1 = (y + 1) * source_height / height
        y_start = max(0, int(math.floor(source_y0)))
        y_end = min(source_height, int(math.ceil(source_y1)))
        for x in range(width):
            source_x0 = x * source_width / width
            source_x1 = (x + 1) * source_width / width
            x_start = max(0, int(math.floor(source_x0)))
            x_end = min(source_width, int(math.ceil(source_x1)))
            sum_r = sum_g = sum_b = sum_a = weight_sum = alpha_weight = 0.0
            for source_y in range(y_start, y_end):
                weight_y = min(source_y1, source_y + 1) - max(source_y0, source_y)
                if weight_y <= 0:
                    continue
                row_base = source_y * source_width * 4
                for source_x in range(x_start, x_end):
                    weight_x = min(source_x1, source_x + 1) - max(source_x0, source_x)
                    if weight_x <= 0:
                        continue
                    weight = weight_x * weight_y
                    index = row_base + source_x * 4
                    alpha = source[index + 3] / 255.0
                    sum_r += source[index] * alpha * weight
                    sum_g += source[index + 1] * alpha * weight
                    sum_b += source[index + 2] * alpha * weight
                    sum_a += source[index + 3] * weight
                    alpha_weight += alpha * weight
                    weight_sum += weight
            target = (y * width + x) * 4
            if weight_sum == 0:
                continue
            output[target + 3] = _clamp_byte(sum_a / weight_sum)
            if alpha_weight > 0:
                output[target] = _clamp_byte((sum_r / weight_sum) / (alpha_weight / weight_sum))
                output[target + 1] = _clamp_byte((sum_g / weight_sum) / (alpha_weight / weight_sum))
                output[target + 2] = _clamp_byte((sum_b / weight_sum) / (alpha_weight / weight_sum))
    return Image(width, height, output, 6, image.has_transparency)


def _resize_bilinear(image: Image, width: int, height: int) -> Image:
    source = image.pixels
    source_width, source_height = image.width, image.height
    output = bytearray(width * height * 4)

    def sample(x: float, y: float) -> tuple[float, float, float, float]:
        x = min(max(x, 0.0), source_width - 1.0)
        y = min(max(y, 0.0), source_height - 1.0)
        x0 = int(math.floor(x))
        y0 = int(math.floor(y))
        x1 = min(x0 + 1, source_width - 1)
        y1 = min(y0 + 1, source_height - 1)
        fx = x - x0
        fy = y - y0
        result = [0.0, 0.0, 0.0, 0.0]
        for corner_x, corner_y, weight in (
            (x0, y0, (1 - fx) * (1 - fy)),
            (x1, y0, fx * (1 - fy)),
            (x0, y1, (1 - fx) * fy),
            (x1, y1, fx * fy),
        ):
            index = (corner_y * source_width + corner_x) * 4
            alpha = source[index + 3] / 255.0
            result[0] += source[index] * alpha * weight
            result[1] += source[index + 1] * alpha * weight
            result[2] += source[index + 2] * alpha * weight
            result[3] += alpha * weight
        return result[0], result[1], result[2], result[3]

    for y in range(height):
        source_y = (y + 0.5) * source_height / height - 0.5
        for x in range(width):
            source_x = (x + 0.5) * source_width / width - 0.5
            red, green, blue, alpha = sample(source_x, source_y)
            target = (y * width + x) * 4
            if alpha > 0:
                output[target] = _clamp_byte(red / alpha)
                output[target + 1] = _clamp_byte(green / alpha)
                output[target + 2] = _clamp_byte(blue / alpha)
            output[target + 3] = _clamp_byte(alpha * 255)
    return Image(width, height, output, 6, image.has_transparency)


def resize_png(image: Image, width: int, height: int, filter_name: str = "auto") -> Image:
    """Resizes [image] to [width]x[height] with the chosen filter."""
    if width <= 0 or height <= 0:
        raise ValueError("target dimensions must be positive")
    if filter_name == "auto":
        filter_name = "box" if width <= image.width and height <= image.height else "bilinear"
    if filter_name == "nearest":
        return _resize_nearest(image, width, height)
    if filter_name == "box":
        return _resize_box(image, width, height)
    if filter_name == "bilinear":
        return _resize_bilinear(image, width, height)
    raise ValueError(f"unknown filter {filter_name!r}")


def composite_png(base: Image, overlay: Image) -> Image:
    """Alpha-composites [overlay] over [base]; both images must match in size."""
    if (base.width, base.height) != (overlay.width, overlay.height):
        raise ValueError("composite images must have identical dimensions")
    output = bytearray(base.pixels)
    for index in range(0, len(output), 4):
        alpha = overlay.pixels[index + 3] / 255.0
        if alpha == 0:
            continue
        inverse = 1.0 - alpha
        for channel in range(3):
            output[index + channel] = _clamp_byte(
                overlay.pixels[index + channel] * alpha + base.pixels[index + channel] * inverse
            )
        output[index + 3] = _clamp_byte(overlay.pixels[index + 3] + base.pixels[index + 3] * inverse)
    has_transparency = any(value != 255 for value in output[3::4])
    return Image(base.width, base.height, output, 6, has_transparency)


def _add_common_options(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--filter", default="auto", choices=("auto", "nearest", "bilinear", "box"))
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--rgb", action="store_true", help="write an opaque RGB PNG")
    group.add_argument("--rgba", action="store_true", help="write an RGBA PNG")


def _write_mode(image: Image, arguments: argparse.Namespace) -> bool:
    if arguments.rgb:
        return False
    if arguments.rgba:
        return True
    return image.has_transparency


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Resize and composite PNG images with the standard library only.")
    commands = parser.add_subparsers(dest="command", required=True)

    info_parser = commands.add_parser("info", help="print image dimensions and color type")
    info_parser.add_argument("images", nargs="+")

    resize_parser = commands.add_parser("resize", help="resize an image")
    resize_parser.add_argument("input")
    resize_parser.add_argument("output")
    resize_parser.add_argument("width", type=int)
    resize_parser.add_argument("height", type=int)
    _add_common_options(resize_parser)

    composite_parser = commands.add_parser("composite", help="alpha-composite OVERLAY over BASE")
    composite_parser.add_argument("base")
    composite_parser.add_argument("overlay")
    composite_parser.add_argument("output")
    _add_common_options(composite_parser)

    arguments = parser.parse_args(argv)
    if arguments.command == "info":
        for path in arguments.images:
            image = load_png(path)
            print(f"{path}: {image.width}x{image.height} color_type={image.color_type}")
        return 0
    if arguments.command == "resize":
        image = resize_png(load_png(arguments.input), arguments.width, arguments.height, arguments.filter)
        save_png(arguments.output, image, alpha=_write_mode(image, arguments))
        return 0
    image = composite_png(load_png(arguments.base), load_png(arguments.overlay))
    save_png(arguments.output, image, alpha=_write_mode(image, arguments))
    return 0


if __name__ == "__main__":
    sys.exit(main())
