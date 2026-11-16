-- Installed by issabel-prosody-auth (Prosody 13).
-- HTTPS for the WebSocket endpoint (wss://<server>:5281/xmpp-websocket).
-- Cross-origin requests are allowed by Prosody's default CORS policy, so the
-- deprecated cross_domain_websocket option is not used.
https_ports = { 5281 }
-- asterisk.pem holds the certificate and its key (key path = certificate path).
https_certificate = "/etc/asterisk/keys/asterisk.pem"
