library(xml2)
library(rvest)
library(httr)
library(jsonlite)
library(tools)

# --------------------------------------------------
# Configuration
# --------------------------------------------------

folder <- "."
image_folder <- file.path(folder, "images")

dir.create(image_folder, showWarnings = FALSE)

min_size <- 4 * 1024

headers <- add_headers(
  `User-Agent` = "Mozilla/5.0"
)

# --------------------------------------------------
# Function for reusing existing images
# --------------------------------------------------


find_existing_image <- function(url, image_folder) {
  
  # Get all existing images
  images <- list.files(
    image_folder,
    pattern = "\\.(jpg|jpeg|png|webp|avif)$",
    full.names = TRUE,
    ignore.case = TRUE
  )
  
  if (length(images) == 0) {
    return(NULL)
  }
  
  # Extract URL slug
  parts <- strsplit(
    sub("\\?.*$", "", url),
    "/"
  )[[1]]
  
  slug <- parts[length(parts) - 1]
  
  # Remove listing ID at end
  slug <- sub("-[0-9]+$", "", slug)
  
  # Normalize strings
  normalize <- function(x) {
    x <- tolower(x)
    x <- gsub("[^a-z0-9]", "", x)
    x
  }
  
  target <- normalize(slug)
  
  image_names <- normalize(
    file_path_sans_ext(basename(images))
  )
  
  # Find closest match using edit distance
  distances <- adist(target, image_names)
  
  best <- which.min(distances)
  
  # Similarity between 0 and 1
  similarity <- 1 -
    distances[best] /
    max(nchar(target), nchar(image_names[best]))
  
  # Require reasonably close match
  if (similarity < 0.65) {
    return(NULL)
  }
  
  message(
    "Matched existing image: ",
    basename(images[best]),
    " (similarity: ",
    round(similarity, 2),
    ")"
  )
  
  images[best]
}

# --------------------------------------------------
# Read .webloc file
# --------------------------------------------------

get_url <- function(webloc) {

  doc <- read_xml(webloc)

  keys <- xml_find_all(doc, ".//dict/key")

  for (key in keys) {

    if (xml_text(key) == "URL") {

      return(xml_text(
        xml_find_first(key, "following-sibling::string[1]")
      ))

    }

  }

  stop("URL not found in ", webloc)

}


# --------------------------------------------------
# Resolve relative URLs
# --------------------------------------------------

resolve_url <- function(base_url, image_url) {

  xml2::url_absolute(image_url, base_url)

}


# --------------------------------------------------
# Download first suitable image
# --------------------------------------------------

download_image <- function(url, filename) {
  
  # Keep existing sufficiently large images
  if (file.exists(filename)) {
    
    if (file.size(filename) > min_size) {
      return(filename)
    }
    
    file.remove(filename)
    
  }
  
  tryCatch({
    
    response <- GET(
      url,
      headers,
      timeout(20)
    )
    
    stop_for_status(response)
    
    page <- read_html(content(response, "raw"))
    
    images <- character()
    
    # Prefer og:image
    og <- html_element(
      page,
      'meta[property="og:image"]'
    )
    
    if (!inherits(og, "xml_missing")) {
      
      og_url <- html_attr(og, "content")
      
      if (!is.na(og_url)) {
        images <- c(images, og_url)
      }
      
    }
    
    # Collect page images
    img_nodes <- html_elements(page, "img")
    
    for (attr in c("src", "data-src", "data-lazy-src")) {
      
      values <- html_attr(img_nodes, attr)
      
      images <- c(
        images,
        values[!is.na(values)]
      )
      
    }
    
    images <- unique(images)
    
    # Try candidates
    for (image_url in images) {
      
      image_url <- resolve_url(url, image_url)
      
      result <- tryCatch({
        
        r <- GET(
          image_url,
          headers,
          timeout(20)
        )
        
        stop_for_status(r)
        
        image_data <- content(r, "raw")
        
        if (length(image_data) > min_size) {
          
          writeBin(image_data, filename)
          
          message("Downloaded: ", basename(filename))
          
          return(filename)
          
        }
        
        NULL
        
      }, error = function(e) NULL)
      
      if (!is.null(result)) {
        return(result)
      }
      
    }
    
    message("No suitable image found: ", url)
    
    NULL
    
  }, error = function(e) {
    
    message("Image failed: ", url, ": ", e$message)
    
    NULL
    
  })
  
}



# --------------------------------------------------
# Process bookmarks
# --------------------------------------------------

weblocs <- sort(
  list.files(
    folder,
    pattern = "\\.webloc$",
    full.names = TRUE
  )
)

items <- list()
counter <- 1

for (webloc in weblocs) {
  
  tryCatch({
    
    url <- get_url(webloc)
    
    name <- tools::file_path_sans_ext(
      basename(webloc)
    )
    
    is_autowereld <- grepl(
      "autowereld.nl",
      url,
      fixed = TRUE
    )
    
    if (is_autowereld) {
      
      # Find manually downloaded image
      image <- find_existing_image(
        url,
        image_folder
      )
      
    } else {
      
      # Original AutoTrack download behavior
      image_file <- file.path(
        image_folder,
        paste0(name, ".jpg")
      )
      
      image <- download_image(
        url,
        image_file
      )
      
    }
    
    items[[length(items) + 1]] <- list(
      
      counter = counter,
      name = name,
      url = url,
      color = "grey",
      
      image = if (!is.null(image)) {
        gsub("\\\\", "/", image)
      } else {
        NULL
      }
      
    )
    
    message("Processed: ", name)
    
  }, error = function(e) {
    
    message(
      "Failed: ",
      basename(webloc),
      ": ",
      e$message
    )
    
  })
  
  counter <- counter + 1
  
}

# for (webloc in weblocs) {
# 
#   tryCatch({
# 
#     url <- get_url(webloc)
# 
#     name <- tools::file_path_sans_ext(
#       basename(webloc)
#     )
# 
#     image_file <- file.path(
#       image_folder,
#       paste0(name, ".jpg")
#     )
# 
#     image <- download_image(
#       url,
#       image_file
#     )
# 
#     items[[length(items) + 1]] <- list(
# 
#       name = name,
# 
#       url = url,
# 
#       image = if (!is.null(image)) {
#         gsub("\\\\", "/", image)
#       } else {
#         NULL
#       }
# 
#     )
# 
#     message("Processed: ", name)
# 
#   }, error = function(e) {
# 
#     message(
#       "Failed: ",
#       basename(webloc),
#       ": ",
#       e$message
#     )
# 
#   })
# 
# }


# --------------------------------------------------
# Generate JavaScript data object
# --------------------------------------------------

json <- toJSON(
  items,
  auto_unbox = TRUE,
  null = "null",
  pretty = TRUE
)

js <- paste0(
  "const bookmarks = ",
  json,
  ";\n"
)

writeLines(
  js,
  file.path(folder, "bookmarks.js"),
  useBytes = TRUE
)


# --------------------------------------------------
# Generate HTML
# --------------------------------------------------

page <- '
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

.controls {
    margin-bottom: 25px;
}

#search {
    padding: 12px;
    width: 100%;
    max-width: 400px;
    border: 1px solid #ccc;
    border-radius: 8px;
    font-size: 15px;
    box-sizing: border-box;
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
    display: block;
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
    height: 100%;
}

#count {
    margin-bottom: 15px;
    color: #777;
    font-size: 14px;
}

.grey {
    background-color: #99999940;
}

.red {
    background-color: #FF000040;
}

.orange {
    background-color: #FFA50040;
}

.green {
    background-color: #00B05040;
}

</style>

</head>

<body>

<h1>Car Bookmarks</h1>

<div class="controls">
    <input
        type="search"
        id="search"
        placeholder="Search bookmarks..."
        aria-label="Search bookmarks"
    >
</div>

<div id="count"></div>

<div class="grid" id="bookmark-grid"></div>

<script src="bookmarks.js"></script>

<script>

// --------------------------------------------------
// Render bookmarks dynamically
// --------------------------------------------------

const grid = document.getElementById("bookmark-grid");
const search = document.getElementById("search");
const count = document.getElementById("count");


function renderBookmarks(items) {

    grid.replaceChildren();

    count.textContent = `${items.length} bookmarks`;

    var counter = 0;
    for (const item of items) {
    
        counter++;

        const card = document.createElement("a");

        card.className = "card";
        card.href = item.url;
        card.target = "_blank";
        card.rel = "noopener noreferrer";

        if (item.image) {

            const img = document.createElement("img");

            img.src = item.image;
            img.loading = "lazy";
            img.alt = item.name;

            card.appendChild(img);

        } else {

            const placeholder = document.createElement("div");

            placeholder.className = "placeholder";
            placeholder.textContent = "No image";

            card.appendChild(placeholder);

        }

        const title = document.createElement("div");

        title.className = "title " + item.color;
        title.textContent = counter + " - " + item.name;

        card.appendChild(title);

        grid.appendChild(card);

    }

}


// --------------------------------------------------
// Search
// --------------------------------------------------

search.addEventListener("input", () => {

    const query = search.value.toLowerCase();

    const filtered = bookmarks.filter(item =>

        item.name.toLowerCase().includes(query) ||
        item.url.toLowerCase().includes(query)

    );

    renderBookmarks(filtered);

});


// Initial rendering
renderBookmarks(bookmarks);

</script>

</body>
</html>
'

writeLines(
  page,
  file.path(folder, "index.html"),
  useBytes = TRUE
)

message(
  "\nCreated index.html with ",
  length(items),
  " bookmarks"
)