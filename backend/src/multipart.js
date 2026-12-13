/**
 * Zero-dependency binary-safe multipart/form-data parser for video, audio & image uploads.
 */
export function parseMultipart(bodyBuffer, contentType) {
  const match = /boundary=(?:"([^"]+)"|([^;]+))/i.exec(contentType || '');
  if (!match) {
    throw new Error('Missing multipart boundary');
  }
  const boundary = `--${(match[1] || match[2]).trim()}`;
  const boundaryBuf = Buffer.from(boundary);
  const headerSep = Buffer.from('\r\n\r\n');

  const fields = {};
  const files = [];

  let pos = bodyBuffer.indexOf(boundaryBuf);
  while (pos !== -1) {
    pos += boundaryBuf.length;
    // End marker "--"
    if (bodyBuffer[pos] === 45 && bodyBuffer[pos + 1] === 45) break;
    // Skip CRLF after boundary
    if (bodyBuffer[pos] === 13 && bodyBuffer[pos + 1] === 10) pos += 2;

    const nextBoundary = bodyBuffer.indexOf(boundaryBuf, pos);
    if (nextBoundary === -1) break;

    const headerEnd = bodyBuffer.indexOf(headerSep, pos);
    if (headerEnd === -1 || headerEnd > nextBoundary) {
      pos = nextBoundary;
      continue;
    }

    const headerText = bodyBuffer.subarray(pos, headerEnd).toString('utf8');
    const dataStart = headerEnd + headerSep.length;
    // Strip trailing CRLF before next boundary
    let dataEnd = nextBoundary;
    if (bodyBuffer[dataEnd - 2] === 13 && bodyBuffer[dataEnd - 1] === 10) {
      dataEnd -= 2;
    }
    const content = bodyBuffer.subarray(dataStart, dataEnd);

    const dispMatch = /Content-Disposition:\s*form-data;\s*name="([^"]+)"(?:;\s*filename="([^"]*)")?/i.exec(headerText);
    const typeMatch = /Content-Type:\s*([^\r\n]+)/i.exec(headerText);

    if (dispMatch) {
      const name = dispMatch[1];
      const filename = dispMatch[2];
      if (filename !== undefined) {
        files.push({
          fieldName: name,
          filename,
          mimeType: (typeMatch ? typeMatch[1].trim() : 'application/octet-stream').toLowerCase(),
          buffer: Buffer.from(content),
        });
      } else {
        fields[name] = content.toString('utf8');
      }
    }
    pos = nextBoundary;
  }

  return { fields, files };
}
