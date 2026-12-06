"""Marketwright's packing (its I.Pack): "csv" is the text as it is; "deflate+base64" is C_EncodingUtil.CompressString
then EncodeBase64. Which zlib framing the game's compressor writes isn't documented, so each is tried."""
import base64
import zlib

WBITS = (15, -15, 31)   # zlib header, raw deflate, gzip


def unpack(enc, data):
    if enc == 'csv':
        return data
    if enc != 'deflate+base64' or not isinstance(data, str):
        return None
    try:
        raw = base64.b64decode(data + '=' * (-len(data) % 4))
    except Exception:
        return None
    for wbits in WBITS:
        try:
            return zlib.decompress(raw, wbits).decode('utf-8', 'replace')
        except zlib.error:
            continue
    return None


def pack(text, wbits=15):
    """For tests and for anything the Forge hands back packed the game's way."""
    c = zlib.compressobj(9, zlib.DEFLATED, wbits)
    raw = c.compress(text.encode('utf-8')) + c.flush()
    return 'deflate+base64', base64.b64encode(raw).decode('ascii')
