from flask import Flask, jsonify


app = Flask(__name__)


@app.route("/")
def home():
    return jsonify({
        "application": "Enterprise E-Commerce Application",
        "status": "Running",
        "version": "1.0"
    })


@app.route("/health")
def health():
    return jsonify({"status": "healthy"}), 200


@app.route("/products")
def products():
    return jsonify({
        "products": [
            {"id": 1, "name": "Laptop"},
            {"id": 2, "name": "Mobile"},
            {"id": 3, "name": "Headphones"}
        ]
    })


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
