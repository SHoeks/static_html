import plistlib
import html
import requests
from bs4 import BeautifulSoup
from pathlib import Path
from urllib.parse import urljoin

FOLDER = Path(".")
IMAGE_FOLDER = FOLDER / "images"
IMAGE_FOLDER.mkdir(exist_ok=True)

HEADERS = {"User-Agent": "Mozilla/5.0"}


def get_url(webloc):
    with open(webloc, "rb") as f:
        return plistlib.load(f)["URL"]


def download_image(url, filename):
    """Download first image larger than 4 KB."""

    MIN_SIZE = 4 * 1024

    # Keep existing images if sufficiently large
    if filename.exists():
        if filename.stat().st_size > MIN_SIZE:
            return filename

        filename.unlink()

    try:
        response = requests.get(url, headers=HEADERS, timeout=20)
        response.raise_for_status()

        soup = BeautifulSoup(response.text, "html.parser")

        # Collect candidate image URLs
        images = []

        # First try og:image
        og = soup.find("meta", property="og:image")
        if og and og.get("content"):
            images.append(og["content"])

        # Then try images on the page
        for img in soup.find_all("img"):
            for attr in ["src", "data-src", "data-lazy-src"]:
                if img.get(attr):
                    images.append(img[attr])

        # Try each image until one is larger than 4 KB
        seen = set()

        for image_url in images:
            image_url = urljoin(url, image_url)

            if image_url in seen:
                continue

            seen.add(image_url)

            try:
                r = requests.get(
                    image_url,
                    headers=HEADERS,
                    timeout=20
                )
                r.raise_for_status()

                if len(r.content) > MIN_SIZE:
                    filename.write_bytes(r.content)
                    print(f"Downloaded: {filename.name}")
                    return filename

            except requests.RequestException:
                continue

        print(f"No suitable image found: {url}")
        return None

    except Exception as e:
        print(f"Image failed: {url}: {e}")
        return None

# def download_image(url, filename):
#     """Download main image from AutoTrack listing."""

#     if filename.exists():
#         return filename

#     try:
#         response = requests.get(url, headers=HEADERS, timeout=20)
#         response.raise_for_status()

#         soup = BeautifulSoup(response.text, "html.parser")

#         # Main listing image
#         image = soup.find("meta", property="og:image")

#         if image:
#             image_url = image.get("content")
#         else:
#             img = soup.find("img")
#             image_url = img.get("src") if img else None

#         if not image_url:
#             return None

#         image_url = urljoin(url, image_url)

#         response = requests.get(
#             image_url, headers=HEADERS, timeout=20
#         )
#         response.raise_for_status()

#         filename.write_bytes(response.content)
#         return filename

#     except Exception as e:
#         print(f"Image failed: {url}: {e}")
#         return None


items = []

for webloc in sorted(FOLDER.glob("*.webloc")):
    try:
        url = get_url(webloc)
        name = webloc.stem

        image_file = IMAGE_FOLDER / f"{name}.jpg"
        image = download_image(url, image_file)

        items.append({
            "name": name,
            "url": url,
            "image": image
        })

        print(f"Processed: {name}")

    except Exception as e:
        print(f"Failed: {webloc.name}: {e}")


# Generate HTML cards
cards = []

for item in items:
    name = html.escape(item["name"])
    url = html.escape(item["url"], quote=True)

    if item["image"]:
        src = html.escape(item["image"].as_posix(), quote=True)
        image_html = f'<img src="{src}" loading="lazy">'
    else:
        image_html = '<div class="placeholder">No image</div>'

    cards.append(f"""
    <a class="card" href="{url}" target="_blank">
        {image_html}
        <div class="title">{name}</div>
    </a>
    """)


page = """
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">

<title>Car Bookmarks</title>

<style>
body {
    font-family: Arial, sans-serif;
    background: #f5f5f5;
    margin: 30px;
}

h1 {
    margin-bottom: 25px;
}

.grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(250px, 1fr));
    gap: 20px;
}

.card {
    background: white;
    border-radius: 10px;
    overflow: hidden;
    text-decoration: none;
    color: #222;
    box-shadow: 0 2px 8px rgba(0,0,0,0.1);
    transition: transform 0.15s;
}

.card:hover {
    transform: translateY(-4px);
}

.card img {
    width: 100%;
    height: 180px;
    object-fit: cover;
}

.placeholder {
    height: 180px;
    display: flex;
    align-items: center;
    justify-content: center;
    background: #ddd;
    color: #777;
}

.title {
    padding: 15px;
    font-size: 15px;
    font-weight: bold;
}
</style>
</head>

<body>

<h1>Car Bookmarks</h1>

<div class="grid">
{cards}
</div>

</body>
</html>
""".replace("{cards}", "\n".join(cards))


(FOLDER / "index.html").write_text(page, encoding="utf-8")

print(f"\nCreated index.html with {len(items)} bookmarks")