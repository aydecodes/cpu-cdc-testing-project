
import cv2
import numpy as np

# 1. Load image
image_path = "D:\\AyDee\\IIT DELHI\\Semester 5\\ELL305\\My Project\\ImageProcessor\\input.png"
image = cv2.imread(image_path)

if image is None:
    raise FileNotFoundError(f"Could not load {image_path}")

# 2. Resize to 32x32
resized = cv2.resize(
    image,
    (128, 128),
    interpolation=cv2.INTER_AREA
)

# 3. Convert to 8-bit grayscale
gray = cv2.cvtColor(resized, cv2.COLOR_BGR2GRAY)

# Ensure uint8 format
gray = gray.astype(np.uint8)

# 4. Save grayscale image
cv2.imwrite("D:\\AyDee\\IIT DELHI\\Semester 5\\ELL305\\My Project\\ImageProcessor\\grayscale_32x32.png", gray)

# 5. Export raw pixel data (row-major order)
gray.tofile("D:\\AyDee\\IIT DELHI\\Semester 5\\ELL305\\My Project\\ImageProcessor\\image_32x32.bin")

# 6. Export pixel values as a text file (useful for debugging)
np.savetxt("D:\\AyDee\\IIT DELHI\\Semester 5\\ELL305\\My Project\\ImageProcessor\\image_32x32.txt", gray, fmt="%3d")

print("Image processing complete!")
print("Dimensions:", gray.shape)
print("Data type:", gray.dtype)
print("Total pixels:", gray.size)
print("Binary file size:", len(gray.tobytes()), "bytes")
