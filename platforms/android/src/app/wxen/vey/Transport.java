// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.Inet6Address;
import java.net.InetSocketAddress;
import java.net.Proxy;
import java.net.Socket;
import java.net.SocketAddress;
import java.net.SocketException;
import java.net.SocketTimeoutException;
import java.net.URI;
import java.net.UnknownHostException;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.FutureTask;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import javax.net.ssl.SSLException;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;
import org.json.JSONObject;

/**
 * A single HTTP/1.1 exchange. Each request explicitly chooses a direct socket
 * or a TLS-wrapped CONNECT proxy. No redirect, cookie store, implicit retries,
 * default proxy or network-wide overrides. The native layer owns route policy.
 */
final class Transport implements AutoCloseable {
    private static final int TIMEOUT = 90000;
    private final Map<String, Socket> sockets = new ConcurrentHashMap<>();
    private final ScheduledExecutorService limits = Executors.newSingleThreadScheduledExecutor();

    // DNS for public pages must not keep a chat worker waiting indefinitely.
    // Idle resolver threads retire and there is no unbounded lookup queue.
    private final ThreadPoolExecutor lookups = new ThreadPoolExecutor(0, 4, 10, TimeUnit.SECONDS,
            new SynchronousQueue<>());
    private final Map<String,Future<InetAddress[]>> pendingLookups = new ConcurrentHashMap<>();
    private static native boolean publicAddress(byte[] bytes);
    private static native String publicFormat(byte[] mime, byte[] encoding);

    interface Stream {
        boolean receive(byte[] bytes, int size);
        boolean cancelled();
    }

    void cancel(String id) {
        Socket socket = sockets.get(id);
        if (socket != null) close(socket);
        Future<?> pending = pendingLookups.get(id);
        if (pending != null) pending.cancel(true);
    }

    public void close() {
        for (Socket socket : sockets.values()) close(socket);
        for (Future<?> pending : pendingLookups.values()) pending.cancel(true);
        lookups.shutdownNow();
        limits.shutdownNow();
    }

    private static void close(Socket socket) {
        try { socket.close(); } catch (IOException ignored) {}
    }

    private static int port(URI uri) { return uri.getPort() < 0 ? 443 : uri.getPort(); }

    private static SSLSocket tls(Socket socket, URI uri) throws IOException {
        SSLSocketFactory factory = (SSLSocketFactory) SSLSocketFactory.getDefault();
        SSLSocket ssl = (SSLSocket)factory.createSocket(socket, uri.getHost(), port(uri), true);
        ssl.setUseClientMode(true);
        ssl.setSoTimeout(TIMEOUT);
        SSLParameters params = ssl.getSSLParameters();
        params.setEndpointIdentificationAlgorithm("HTTPS");
        ssl.setSSLParameters(params);
        ssl.startHandshake();
        return ssl;
    }

    // Keep the underlying network descriptor private. Conscrypt must wrap the
    // tunnel's decrypted streams, never the descriptor of the outer TLS link.
    private static final class Tunnel extends Socket {
        private final SSLSocket outer;
        Tunnel(SSLSocket outer) { this.outer = outer; }
        @Override public InputStream getInputStream() throws IOException { return outer.getInputStream(); }
        @Override public OutputStream getOutputStream() throws IOException { return outer.getOutputStream(); }
        @Override public boolean isConnected() { return outer.isConnected(); }
        @Override public boolean isClosed() { return outer.isClosed(); }
        @Override public boolean isBound() { return outer.isBound(); }
        @Override public InetAddress getInetAddress() { return outer.getInetAddress(); }
        @Override public InetAddress getLocalAddress() { return outer.getLocalAddress(); }
        @Override public int getPort() { return outer.getPort(); }
        @Override public int getLocalPort() { return outer.getLocalPort(); }
        @Override public SocketAddress getRemoteSocketAddress() { return outer.getRemoteSocketAddress(); }
        @Override public int getSoTimeout() throws SocketException { return outer.getSoTimeout(); }
        @Override public void setSoTimeout(int timeout) throws SocketException { outer.setSoTimeout(timeout); }
        @Override public void setTcpNoDelay(boolean enabled) throws SocketException { outer.setTcpNoDelay(enabled); }
        @Override public boolean getTcpNoDelay() throws SocketException { return outer.getTcpNoDelay(); }
        @Override public void close() throws IOException { outer.close(); }
    }

    private static String line(InputStream input) throws IOException {
        ByteArrayOutputStream line = new ByteArrayOutputStream();
        for (int n = 0; n < 8192; n++) {
            int b = input.read();
            if (b < 0) throw new EOFException();
            if (b == '\r') {
                if (input.read() != '\n') throw new IOException();
                return new String(line.toByteArray(), StandardCharsets.ISO_8859_1);
            }
            if (b == '\n' || b == 0) throw new IOException();
            line.write(b);
        }
        throw new IOException();
    }

    static int headers(InputStream input, Map<String,String> values) throws IOException {
        return headers(input,values,false);
    }

    static int headers(InputStream input, Map<String,String> values, boolean page) throws IOException {
        String[] parts = line(input).split(" ", 3);
        if (parts.length < 2 || !(parts[0].equals("HTTP/1.1") || parts[0].equals("HTTP/1.0"))
                || !parts[1].matches("[0-9]{3}")) throw new IOException();
        final int code = Integer.parseInt(parts[1]);
        int count = 0, total = 0;
        values.clear();
        while (true) {
            String header = line(input);
            if (header.isEmpty()) break;
            if (++count > 160 || (total += header.length()) > 64 * 1024) throw new IOException();
            int colon = header.indexOf(':');
            if (colon <= 0 || header.charAt(colon - 1) <= ' ') throw new IOException();
            String name = header.substring(0, colon).toLowerCase(Locale.US);
            if (page && code == 200 && (name.equals("content-type") || name.equals("content-encoding")) &&
                    (values.containsKey(name) || header.substring(colon+1).trim().isEmpty()))
                throw new PageError("page_type");
            if ((name.equals("content-length") || name.equals("transfer-encoding")
                    || name.equals("mcp-session-id") || name.equals("location")) && values.containsKey(name)) throw new IOException();
            values.put(name, header.substring(colon + 1).trim());
        }
        return code;
    }

    private static boolean read(InputStream input, Stream stream, byte[] buf, long length) throws IOException {
        while (length != 0) {
            if (stream.cancelled()) return false;
            int n = input.read(buf, 0, length < 0 ? buf.length : (int)Math.min(length, buf.length));
            if (n < 0) {
                if (length > 0) throw new EOFException();
                break;
            }
            if (!stream.receive(buf,n)) return false;
            if (length > 0) length -= n;
        }
        return true;
    }

    static void body(InputStream input, Map<String,String> fields, Stream stream) throws IOException {
        String encoding = fields.get("content-encoding");
        if (encoding != null && !encoding.equalsIgnoreCase("identity")) throw new IOException();
        String transfer = fields.get("transfer-encoding");
        String length = fields.get("content-length");
        byte[] chunk = new byte[16384];
        if (transfer == null) {
            if (length != null && !length.matches("[0-9]{1,10}")) throw new IOException();
            read(input, stream, chunk, length == null ? -1 : Long.parseLong(length));
            return;
        }
        if (length != null || !transfer.equalsIgnoreCase("chunked")) throw new IOException();
        while (true) {
            String hex = line(input).split(";", 2)[0];
            if (!hex.matches("[0-9a-fA-F]{1,8}")) throw new IOException();
            long n = Long.parseLong(hex,16);
            if (n == 0) {
                for (int i=0; i<32; i++) if (line(input).isEmpty()) return;
                throw new IOException();
            }
            if (!read(input, stream, chunk, n)) return;
            if (!line(input).isEmpty()) throw new IOException();
        }
    }

    // Error bodies never enter the success stream. Only a complete, bounded
    // model response may be classified in the shared native coordinator.
    static boolean modelErrorStatus(int code) {
        return code == 400 || code == 402 || code == 403 || code == 422 || code == 429;
    }
    static String modelProblem(InputStream input, Map<String,String> fields, Stream stream) throws IOException {
        ByteArrayOutputStream body = new ByteArrayOutputStream();
        Stream capture = new Stream() {
            boolean overflow;
            public boolean cancelled() {return overflow || stream.cancelled();}
            public boolean receive(byte[] bytes, int count) {
                if (count > 8192 - body.size()) overflow = true;
                else body.write(bytes, 0, count);
                return !overflow;
            }
        };
        body(input, fields, capture);
        return capture.cancelled() ? "" : StandardCharsets.UTF_8.newDecoder()
                .decode(java.nio.ByteBuffer.wrap(body.toByteArray())).toString();
    }

    private static final class PageError extends IOException {
        private static final long serialVersionUID = 1L;
        final String code;
        PageError(String code) { this.code=code; }
    }

    static InetSocketAddress pagePeer(InetAddress peer) throws IOException {
        if ((peer instanceof Inet6Address && ((Inet6Address)peer).getScopeId()!=0) ||
                !publicAddress(peer.getAddress())) throw new PageError("page_destination");
        return new InetSocketAddress(peer,443);
    }

    InetSocketAddress resolvePage(String id, Callable<InetAddress[]> resolve, Stream stream,
                                  int timeout) throws IOException {
        FutureTask<InetAddress[]> lookup = new FutureTask<>(resolve);
        pendingLookups.put(id,lookup);
        try {
            if (stream.cancelled()) throw new IOException();
            lookups.execute(lookup);
            InetAddress[] peers = lookup.get(timeout,TimeUnit.MILLISECONDS);
            if (peers.length == 0) throw new UnknownHostException();
            // Connect to exactly the checked numeric answer, keeping the original
            // hostname for the TLS endpoint check and HTTP Host header only.
            return pagePeer(peers[0]);
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            throw new IOException();
        } catch (ExecutionException ex) {
            if (ex.getCause() instanceof UnknownHostException) throw new UnknownHostException();
            throw new IOException();
        } catch (TimeoutException ex) {
            throw new SocketTimeoutException();
        } finally {
            pendingLookups.remove(id,lookup);
            lookup.cancel(true);
        }
    }

    static String pageFormat(Map<String,String> fields) throws IOException {
        String length = fields.get("content-length");
        if (length != null && length.matches("[0-9]{1,10}") && Long.parseLong(length) > 1400000)
            throw new PageError("large");
        if (fields.containsKey("content-range")) throw new PageError("page_type");
        String type = publicFormat(fields.getOrDefault("content-type","").getBytes(StandardCharsets.ISO_8859_1),
                fields.getOrDefault("content-encoding","").getBytes(StandardCharsets.ISO_8859_1));
        if (type == null) throw new PageError("page_type");
        return type;
    }

    private static int tunnel(Socket socket, URI proxy, URI origin) throws IOException {
        String destination = origin.getHost() + ":" + port(origin);
        String login = proxy.getRawUserInfo();
        if (login == null || !login.matches("[A-Za-z0-9_-]+:[A-Za-z0-9_-]+")) throw new IOException();
        String auth = Base64.getEncoder().encodeToString(login.getBytes(StandardCharsets.US_ASCII));
        String request = "CONNECT " + destination + " HTTP/1.1\r\nHost: " + destination +
                "\r\nProxy-Authorization: Basic " + auth + "\r\n\r\n";
        OutputStream stream = socket.getOutputStream();
        stream.write(request.getBytes(StandardCharsets.US_ASCII));
        stream.flush();
        return headers(socket.getInputStream(), new HashMap<>());
    }

    private static void send(Socket socket, URI uri, JSONObject spec) throws Exception {
        String path = uri.getRawPath();
        if (path == null || path.isEmpty()) path = "/";
        if (uri.getRawQuery() != null) path += "?" + uri.getRawQuery();
        String method = spec.getString("method");
        StringBuilder request = new StringBuilder(method).append(' ').append(path)
                .append(" HTTP/1.1\r\nHost: ").append(uri.getRawAuthority())
                .append("\r\nConnection: close\r\nAccept-Encoding: identity\r\n");
        JSONObject fields = spec.getJSONObject("headers");
        for (Iterator<String> it = fields.keys(); it.hasNext();) {
            String key = it.next();
            request.append(key).append(": ").append(fields.getString(key)).append("\r\n");
        }
        byte[] bytes = spec.getString("body").getBytes(StandardCharsets.UTF_8);
        if (method.equals("POST")) request.append("Content-Length: ").append(bytes.length).append("\r\n");
        request.append("\r\n");
        OutputStream out = socket.getOutputStream();
        out.write(request.toString().getBytes(StandardCharsets.UTF_8));
        if (bytes.length > 0) out.write(bytes);
        out.flush();
    }

    byte[] perform(JSONObject spec, Stream stream) throws Exception {
        String id = spec.getString("id");
        JSONObject result = new JSONObject();
        final boolean page=spec.optBoolean("publicPage",false);
        URI origin = new URI(spec.getString("url"));
        URI proxy = spec.getString("proxy").isEmpty() ? null : new URI(spec.getString("proxy"));
        // Native page::permitted has already checked this immutable request.
        if (page && (proxy!=null || spec.optBoolean("localChat",false) || spec.optBoolean("modelRequest",false) ||
                spec.optBoolean("modelDiscovery",false) || !"GET".equals(spec.getString("method")) ||
                !"https".equals(origin.getScheme()) || origin.getHost()==null ||
                !origin.getHost().equals(origin.getRawAuthority()) || origin.getRawQuery()!=null ||
                origin.getRawFragment()!=null || !spec.getString("body").isEmpty() ||
                spec.getJSONObject("headers").length()!=1 ||
                !"text/html,text/plain".equals(spec.getJSONObject("headers").optString("Accept",""))))
            return result.put("error","page_destination").toString().getBytes(StandardCharsets.UTF_8);
        if (!"https".equals(origin.getScheme()) || origin.getRawUserInfo() != null ||
                (proxy != null && !"https".equals(proxy.getScheme()))) throw new IOException();
        final boolean localChat=spec.optBoolean("localChat",false);
        if(localChat) {
            int port=origin.getPort();
            String expected="https://127.0.0.1:"+port+"/v1/chat/completions";
            if(proxy!=null || port<1 || port>65535 || !expected.equals(origin.toString()) ||
                    !"POST".equals(spec.getString("method")))throw new IOException();
        }
        URI target = proxy == null ? origin : proxy;
        final int wanted = spec.optInt("timeoutMillis", 0);
        final int remaining = page ? (wanted == 0 ? 20000 : Math.min(wanted,20000)) : wanted;
        final boolean sustained = remaining > 0 && spec.optBoolean("modelRequest", false) && !localChat;
        if (remaining < 0 || remaining > (sustained ? 7200000 : 300000)) throw new IOException();
        final AtomicBoolean expired = new AtomicBoolean();
        Socket raw = new Socket(Proxy.NO_PROXY);
        sockets.put(id, raw);
        ScheduledFuture<?> timeout = limits.schedule(() -> {
            expired.set(true);
            close(raw);
        }, remaining > 0 ? remaining : 300000, TimeUnit.MILLISECONDS);
        try (Socket connection = raw) {
            if (stream.cancelled()) throw new IOException();
            InetSocketAddress address;
            if (page) address=resolvePage(id, () -> InetAddress.getAllByName(origin.getHost()),stream,remaining);
            else address=localChat
                    ? new InetSocketAddress(InetAddress.getByAddress(new byte[]{127,0,0,1}),port(origin))
                    : new InetSocketAddress(target.getHost(), port(target));
            if (page && (stream.cancelled() || raw.isClosed())) throw new IOException();
            connection.connect(address,15000);
            raw.setSoTimeout(TIMEOUT);
            raw.setTcpNoDelay(true);
            try (SSLSocket outer = tls(raw, target)) {
                if (proxy != null) {
                    int status = tunnel(outer,proxy,origin);
                    result.put("proxyStatus",status);
                    if (status != 200) return result.toString().getBytes(StandardCharsets.UTF_8);
                }
                try (SSLSocket inner = proxy == null ? outer : tls(new Tunnel(outer),origin)) {
                    if (stream.cancelled()) throw new IOException();
                    // Keep connection and handshake limits unchanged. A model
                    // may be silent during thinking, even inside a CONNECT tunnel.
                    if (sustained) {
                        raw.setSoTimeout(remaining);
                        outer.setSoTimeout(remaining);
                        inner.setSoTimeout(remaining);
                    }
                    send(inner,origin,spec);
                    InputStream input = new BufferedInputStream(inner.getInputStream(), 16384);
                    Map<String,String> fields = new HashMap<>();
                    int code = headers(input, fields, page);
                    for (int n=0; n<4 && code>=100 && code<200; n++) code = headers(input,fields,page);
                    // The public Gitee catalog issues one short-lived download URL.
                    // Only this exact read-only, credential-free request may follow it.
                    if (!page && code==302 && !stream.cancelled() && "GET".equals(spec.getString("method"))
                            && spec.getJSONObject("headers").length()==0 && spec.getString("body").isEmpty()
                            && "https://gitee.com/wxever/vey-plugins/raw/main/index.json".equals(origin.toString())) {
                        String next=fields.get("location");
                        if (next!=null && next.length()<=4096 && next.startsWith(
                              "https://raw.giteeusercontent.com/wxever/vey-plugins/raw/main/index.json?")
                              && next.indexOf('#')<0 && next.indexOf('@')<0 && next.indexOf('\\')<0
                              && next.matches("[!-~]+")) {
                            return perform(new JSONObject(spec.toString()).put("url",next),stream);
                        }
                    }
                    result.put("status",code);
                    if (code >= 200 && code < 300) {
                        if (page) {
                            if (code != 200) throw new PageError("page_type");
                            String type=pageFormat(fields);
                            int end=type.indexOf(';');
                            result.put("pageMime",end<0 ? type : type.substring(0,end));
                            result.put("pageASCII",end>=0);
                        } else result.put("session",fields.get("mcp-session-id"));
                        if (code != 204) body(input, fields, stream);
                    } else if (modelErrorStatus(code) && (spec.optBoolean("modelRequest", false)
                            || spec.optBoolean("modelDiscovery", false))) {
                        result.put("modelError", modelProblem(input, fields, stream));
                    }
                }
            }
        } catch (PageError e) {
            result.put("error",e.code);
        } catch (UnknownHostException e) {
            result.put("error","dns");
        } catch (SSLException e) {
            result.put("error","tls");
        } catch (SocketTimeoutException e) {
            result.put("error","timeout");
        } catch (Exception e) {
            result.put("error","network");
        } finally {
            timeout.cancel(false);
            sockets.remove(id,raw);
        }
        if (remaining > 0 && expired.get()) result.put("error","timeout");
        return result.toString().getBytes(StandardCharsets.UTF_8);
    }
}
