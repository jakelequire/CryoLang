# TLS test fixtures

Throwaway self-signed certificate and key for the loopback TLS and HTTPS
tests under `tests/tests/stdlib/` (`net_tls_conn.cryo`, `net_tls_async.cryo`,
`net_https.cryo`). The certificate names `localhost` in its subject
alternative names and no IP address. The HTTPS tests add it as a client's
root, verify a server against it by the name `localhost`, and expect
`127.0.0.1` to be refused; nothing outside these tests trusts it.

The name has to be in the subject alternative names: a client matches the
host it asked for against those alone, and OpenSSL no longer falls back to
the subject's common name.

Regenerate the certificate from the key with:

```
openssl req -x509 -key key.pem -out cert.pem -days 36500 \
    -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost"
```

and a new key as well with `-newkey rsa:2048 -keyout key.pem -nodes` in
place of `-key key.pem`.
