import base64, socketserver, threading

MAIL = (b"From: =?ISO-8859-2?Q?Za=BF=F3=B3=E6?= <a@example.com>\r\n"
        b"Subject: =?UTF-8?B?" + base64.b64encode("Cześć".encode()) + b"?=\r\n"
        b'Content-Type: multipart/alternative; boundary="xx"\r\n\r\n'
        b"--xx\r\nContent-Type: text/plain; charset=UTF-8\r\n"
        b"Content-Transfer-Encoding: quoted-printable\r\n\r\n"
        b"G=C4=99=C5=9B =\r\nOK\r\n--xx--\r\n")

class IMAP(socketserver.StreamRequestHandler):
    def handle(self):
        send = self.wfile.write
        send(b"* OK ready\r\n")
        for line in self.rfile:
            tag, command = line.decode().rstrip().split(" ", 1)
            if command.startswith("LOGIN") and command != 'LOGIN "me@gmail.com" "secret"':
                send(f"{tag} NO bad password\r\n".encode())
                continue
            if command.startswith("LIST"):
                send(b'* LIST (\\HasNoChildren \\Sent) "/" "[Gmail]/Wys&AUI-ane"\r\n')
            if command.startswith("EXAMINE"):
                send(b"* 1 EXISTS\r\n")
            if command.startswith("FETCH"):
                send(b'* 1 FETCH (UID 7 INTERNALDATE " 3-Dec-2026 10:00:00 +0100" BODY[]<0> {%d}\r\n' % len(MAIL))
                send(MAIL + b")\r\n")
            send(f"{tag} OK done\r\n".encode())

class SMTP(socketserver.StreamRequestHandler):
    def handle(self):
        send = self.wfile.write
        send(b"220 ready\r\n")
        data = False
        for line in self.rfile:
            if data:
                if line == b".\r\n":
                    data = False
                    send(b"250 queued\r\n")
            elif line.startswith(b"EHLO"):
                send(b"250-hello\r\n250 AUTH PLAIN\r\n")
            elif line.startswith(b"AUTH"):
                send(b"235 ok\r\n")
            elif line.startswith(b"DATA"):
                data = True
                send(b"354 go\r\n")
            else:
                send(b"250 ok\r\n")

socketserver.ThreadingTCPServer.allow_reuse_address = True
smtp = socketserver.ThreadingTCPServer(("127.0.0.1", 2525), SMTP)
threading.Thread(target=smtp.serve_forever, daemon=True).start()
socketserver.ThreadingTCPServer(("127.0.0.1", 1143), IMAP).serve_forever()
