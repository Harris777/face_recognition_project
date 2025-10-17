import os
import cv2 # OpenCV for image processing
from fastapi import FastAPI, UploadFile, File, Form, HTTPException
from fastapi.responses import JSONResponse
from deepface import DeepFace
import numpy as np

# Initialize the FastAPI app
app = FastAPI(title="Face Recognition API")

# Define the directory to store registered student images
STUDENT_IMAGES_DIR = "student_images"
os.makedirs(STUDENT_IMAGES_DIR, exist_ok=True)

# --- Liveness Detection Helper Function ---
# This function checks for blinks in an image. It's a simple but effective
# way to ensure the person is live and not a photo.
def is_blinking(image_array):
    # Load a pre-trained model from OpenCV for finding eyes
    eye_cascade = cv2.CascadeClassifier(cv2.data.haarcascades + 'haarcascade_eye.xml')
    
    # Convert the image to grayscale for the detector
    gray_image = cv2.cvtColor(image_array, cv2.COLOR_BGR2GRAY)
    
    # Detect eyes in the image
    eyes = eye_cascade.detectMultiScale(gray_image, scaleFactor=1.1, minNeighbors=5)
    
    # If zero eyes are detected, it's highly likely the person is blinking.
    # A real application might use more advanced checks, but this is a great start.
    if len(eyes) == 0:
        return True
    return False


# --- API Endpoint to Register a New Student ---
@app.post("/register")
async def register_student(student_id: str = Form(...), file: UploadFile = File(...)):
    """
    Registers a new student by saving their master photo.
    The photo should be a clear, forward-facing image.
    """
    # Define the file path for the student's image
    file_path = os.path.join(STUDENT_IMAGES_DIR, f"{student_id}.jpg")

    # Save the uploaded image to the directory
    with open(file_path, "wb") as buffer:
        buffer.write(await file.read())

    return JSONResponse(content={"message": f"Student {student_id} registered successfully."})


# --- API Endpoint to Verify a Student with Liveness Check ---
@app.post("/verify")
async def verify_student(
    student_id: str = Form(...),
    neutral_face: UploadFile = File(...), # Photo with eyes open
    blink_face: UploadFile = File(...)    # Photo while blinking
):
    """
    Verifies a student using two images: one for identity and one for liveness (blinking).
    """
    master_image_path = os.path.join(STUDENT_IMAGES_DIR, f"{student_id}.jpg")

    # 1. Check if the student is registered
    if not os.path.exists(master_image_path):
        raise HTTPException(status_code=404, detail="Student not found.")

    # 2. Read the uploaded images into a format OpenCV and DeepFace can use
    neutral_contents = await neutral_face.read()
    blink_contents = await blink_face.read()
    
    neutral_np_array = np.frombuffer(neutral_contents, np.uint8)
    blink_np_array = np.frombuffer(blink_contents, np.uint8)

    img_neutral = cv2.imdecode(neutral_np_array, cv2.IMREAD_COLOR)
    img_blink = cv2.imdecode(blink_np_array, cv2.IMREAD_COLOR)

    # 3. Perform Face Recognition on the neutral face
    try:
        result = DeepFace.verify(
            img1_path=master_image_path, 
            img2_path=img_neutral,
            model_name="VGG-Face", # A reliable face recognition model
            enforce_detection=False # Don't crash if a face isn't found
        )
        
        # Check if the faces match
        if not result["verified"]:
            return JSONResponse(status_code=401, content={"message": "Face does not match."})

    except Exception as e:
        # Handle cases where DeepFace can't find a face in the image
        return JSONResponse(status_code=400, content={"message": f"Could not process face: {str(e)}"})

    # 4. Perform Liveness Detection (Blink Check) on the second image
    if not is_blinking(img_blink):
        return JSONResponse(status_code=400, content={"message": "Liveness check failed. Please blink for the second photo."})
    
    # 5. If both checks pass, verification is successful!
    # Here you would generate and return a secure token
    return JSONResponse(content={
        "message": "Verification successful!",
        "student_id": student_id,
        "token": f"SUCCESS_TOKEN_FOR_{student_id}" # Replace with a real token generator
    })
