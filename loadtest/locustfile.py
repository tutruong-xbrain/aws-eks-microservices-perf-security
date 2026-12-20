"""External Locust load profile for AWS EKS microservices benchmarking (A0-A3).

Runs strictly outside the target Kubernetes cluster so load generation never
competes with cluster CPU or triggers artificial Karpenter node scaling.
Scoped purely to core storefront journeys (Browse, Cart, Checkout) with no
AI assistant calls.
"""

import json
import os
import random
import uuid
from pathlib import Path

from locust import HttpUser, between, task

CATEGORIES = [
    "binoculars",
    "telescopes",
    "accessories",
    "assembly",
    "travel",
    "books",
    None,
]

PRODUCTS = [
    "0PUK6V6EV0",
    "1YMWWN1N4O",
    "2ZYFJ3GM2N",
    "66VCHSJNUP",
    "6E92ZMYYFZ",
    "9SIQT8TOJO",
    "L9ECAV7KIM",
    "LS4PSXUNUM",
    "OLJCESPC7Z",
    "HQTGWGPNH4",
]

DEFAULT_PERSON = {
    "email": "benchmark-user@example.com",
    "address": {
        "streetAddress": "123 Cloud Native Way",
        "city": "Da Nang",
        "state": "DN",
        "country": "Vietnam",
        "zipCode": "550000",
    },
    "userCurrency": "USD",
    "creditCard": {
        "creditCardNumber": "4242-4242-4242-4242",
        "creditCardCvv": 123,
        "creditCardExpirationYear": 2030,
        "creditCardExpirationMonth": 12,
    },
}

_people_file = Path(os.environ.get("PEOPLE_JSON", Path(__file__).with_name("people.json")))
PEOPLE = json.loads(_people_file.read_text(encoding="utf-8")) if _people_file.exists() else [DEFAULT_PERSON]


class StorefrontUser(HttpUser):
    wait_time = between(1, 10)

    @task(1)
    def index(self):
        self.client.get("/", name="/")

    @task(10)
    def browse_product(self):
        product = random.choice(PRODUCTS)
        self.client.get(f"/api/products/{product}", name="/api/products/[id]")

    @task(3)
    def get_recommendations(self):
        product = random.choice(PRODUCTS)
        self.client.get(
            "/api/recommendations",
            params={"productIds": [product]},
            name="/api/recommendations",
        )

    @task(2)
    def get_product_reviews(self):
        product = random.choice(PRODUCTS)
        self.client.get(f"/api/product-reviews/{product}", name="/api/product-reviews/[id]")

    @task(3)
    def get_ads(self):
        category = random.choice(CATEGORIES)
        self.client.get("/api/data/", params={"contextKeys": [category]}, name="/api/data/")

    @task(3)
    def view_cart(self):
        self.client.get("/api/cart", name="/api/cart")

    @task(2)
    def add_to_cart(self, user_id=""):
        uid = user_id or str(uuid.uuid1())
        product = random.choice(PRODUCTS)
        qty = random.choice([1, 2, 3, 4, 5, 10])
        self.client.get(f"/api/products/{product}", name="/api/products/[id]")
        self.client.post(
            "/api/cart",
            json={"item": {"productId": product, "quantity": qty}, "userId": uid},
            name="/api/cart",
        )

    @task(1)
    def checkout_single(self):
        uid = str(uuid.uuid1())
        self.add_to_cart(user_id=uid)
        payload = dict(random.choice(PEOPLE))
        payload["userId"] = uid
        self.client.post("/api/checkout", json=payload, name="/api/checkout")

    @task(1)
    def checkout_multi(self):
        uid = str(uuid.uuid1())
        for _ in range(random.choice([2, 3, 4])):
            self.add_to_cart(user_id=uid)
        payload = dict(random.choice(PEOPLE))
        payload["userId"] = uid
        self.client.post("/api/checkout", json=payload, name="/api/checkout")
