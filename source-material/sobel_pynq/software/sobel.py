
import cv2
import numpy as np
import matplotlib.pyplot as plt

# Load 128x128 grayscale image
image = cv2.imread("grayscale_128x128.png", cv2.IMREAD_GRAYSCALE)

if image is None:
    raise FileNotFoundError("Could not load grayscale image")

# Verify dimensions
print("Input dimensions:", image.shape)

# Sobel kernels
Gx_kernel = np.array([
    [-1, 0, 1],
    [-2, 0, 2],
    [-1, 0, 1]
], dtype=np.int16)

Gy_kernel = np.array([
    [-1, -2, -1],
    [ 0,  0,  0],
    [ 1,  2,  1]
], dtype=np.int16)

# Calculate horizontal and vertical gradients
Gx = cv2.filter2D(
    image, cv2.CV_16S, Gx_kernel,
    borderType=cv2.BORDER_CONSTANT
)

Gy = cv2.filter2D(
    image, cv2.CV_16S, Gy_kernel,
    borderType=cv2.BORDER_CONSTANT
)

# Calculate approximate gradient magnitude
G = np.abs(Gx.astype(np.int32)) + np.abs(Gy.astype(np.int32))

# Clamp output to 8-bit range
sobel_output = np.clip(G, 0, 255).astype(np.uint8)

# Save output
cv2.imwrite("sobel_output.png", sobel_output)

# Save raw output for FPGA comparison
sobel_output.tofile("sobel_output.bin")

# Display results
plt.figure(figsize=(10, 5))

plt.subplot(1, 2, 1)
plt.imshow(image, cmap="gray", vmin=0, vmax=255)
plt.title("Original Grayscale")
plt.axis("off")

plt.subplot(1, 2, 2)
plt.imshow(sobel_output, cmap="gray", vmin=0, vmax=255)
plt.title("Sobel Edge Detection")
plt.axis("off")

plt.tight_layout()
plt.show()

print("Sobel processing complete!")
print("Output dimensions:", sobel_output.shape)
print("Output size:", sobel_output.nbytes, "bytes")
