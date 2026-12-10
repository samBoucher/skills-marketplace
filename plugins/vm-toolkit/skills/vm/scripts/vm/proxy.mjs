// Small HTTP proxy that runs on the Mac. VM traffic sent through it leaves from the Mac's own sockets, which Cloudflare
// WARP handles, instead of the VM's NATed traffic, which WARP drops for some destinations (github.com, devolutions.net).
// Usage: node proxy.mjs <port>   (listens on 127.0.0.1 only; the VM reaches it through `ssh -R`)
import http from 'node:http';
import net from 'node:net';

const port = Number(process.argv[2] || 18080);

const server = http.createServer((req, res) => {
  // Plain http:// requests arrive with an absolute URL.
  let target;
  try {
    target = new URL(req.url);
  } catch {
    res.writeHead(400).end('absolute URL expected');
    return;
  }
  const upstream = http.request(
    { host: target.hostname, port: target.port || 80, method: req.method, path: target.pathname + target.search, headers: req.headers },
    (up) => {
      res.writeHead(up.statusCode, up.headers);
      up.pipe(res);
    },
  );
  upstream.on('error', () => res.destroy());
  req.pipe(upstream);
});

// https:// and everything else: CONNECT host:port, then a raw tunnel.
server.on('connect', (req, client, head) => {
  const [host, p] = req.url.split(':');
  const upstream = net.connect(Number(p) || 443, host, () => {
    client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
    if (head.length) upstream.write(head);
    upstream.pipe(client);
    client.pipe(upstream);
  });
  upstream.on('error', () => client.destroy());
  client.on('error', () => upstream.destroy());
});

server.listen(port, '127.0.0.1', () => console.log(`proxy listening on 127.0.0.1:${port}`));
