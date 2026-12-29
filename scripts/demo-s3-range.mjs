// Loaded into the demo backend's S3 stand-in by scripts/demo-tape.sh. Real S3 answers byte-range
// requests and iOS refuses to stream a video from a server that doesn't, but the stand-in always
// sends the whole file. This turns its full answer to a Range request into the 206 S3 would send.
import http from "node:http";

const response = http.ServerResponse.prototype;
const { writeHead, end } = response;
const held = new WeakMap();

response.writeHead = function (status, ...rest) {
  const isRangeRead = this.req?.method === "GET" && this.req.headers.range;
  if (status !== 200 || !isRangeRead) return writeHead.call(this, status, ...rest);
  held.set(this, rest.find((value) => typeof value === "object") ?? {});
  return this;
};

response.end = function (body, ...rest) {
  const headers = held.get(this);
  if (!headers) return end.call(this, body, ...rest);
  held.delete(this);

  const bytes = Buffer.from(body ?? "");
  const [, first, last] = /^bytes=(\d*)-(\d*)$/.exec(this.req.headers.range) ?? [];
  if (!first && !last) {
    writeHead.call(this, 200, headers);
    return end.call(this, bytes, ...rest);
  }
  const start = first ? Number(first) : Math.max(bytes.length - Number(last), 0);
  const stop = Math.min(first && last ? Number(last) : bytes.length - 1, bytes.length - 1);
  if (start > stop) {
    writeHead.call(this, 416, { "Content-Range": `bytes */${bytes.length}` });
    return end.call(this);
  }
  writeHead.call(this, 206, {
    ...headers,
    "Accept-Ranges": "bytes",
    "Content-Range": `bytes ${start}-${stop}/${bytes.length}`,
    "Content-Length": String(stop - start + 1),
  });
  return end.call(this, bytes.subarray(start, stop + 1), ...rest);
};
