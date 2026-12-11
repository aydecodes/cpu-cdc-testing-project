import numpy as np

WIDTH = 640
HEIGHT = 480

def generate_image():
    image = np.zeros((HEIGHT, WIDTH), dtype=np.uint8)
    image[:, WIDTH // 2:] = 255
    return image

def sobel(image):
    h, w = image.shape

    gx_kernel = np.array([
        [-1, 0, 1],
        [-2, 0, 2],
        [-1, 0, 1]
    ])

    gy_kernel = np.array([
        [-1, -2, -1],
        [ 0,  0,  0],
        [ 1,  2,  1]
    ])

    output = np.zeros((h-2, w-2), dtype=np.uint8)

    for y in range(h-2):
        for x in range(w-2):
            window = image[y:y+3, x:x+3].astype(np.int32)

            gx = np.sum(window * gx_kernel)
            gy = np.sum(window * gy_kernel)

            magnitude = abs(gx) + abs(gy)
            output[y, x] = min(magnitude, 255)

    return output

if __name__ == "__main__":
    image = generate_image()
    result = sobel(image)

    print("Input dimensions:", image.shape)
    print("Output dimensions:", result.shape)
    print("Nonzero pixels:", np.count_nonzero(result))
    print("Maximum output:", np.max(result))

    np.save("expected_output.npy", result)

    print("Reference output saved.")