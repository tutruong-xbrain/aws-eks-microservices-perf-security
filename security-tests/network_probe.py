"""Run inside the temporary product-reviews Deployment."""
import socket
import sys

for host in ("product-catalog", "payment"):
    address = socket.gethostbyname(host)
    blocked = host == "payment" and sys.argv[1] == "after"
    try:
        with socket.create_connection((address, 8080), timeout=5):
            if blocked:
                raise RuntimeError("payment was reachable")
    except TimeoutError:
        if not blocked:
            raise
    print("PASS network", host, "timeout" if blocked else "connected")
