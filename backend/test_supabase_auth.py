"""
Test Supabase Authentication Flow
Tests: signup, signin, profile management, and error handling
"""
import httpx
import uuid
import json

BASE = "http://localhost:8000"

def print_result(name, status, data):
    mark = "PASS" if status else "FAIL"
    print(f"  [{mark}] {name}")
    if isinstance(data, str):
        print(f"       {data}")
    else:
        print(f"       {json.dumps(data, indent=2)[:200]}")

print("=" * 60)
print("MINDRION - SUPABASE AUTH TEST")
print("=" * 60)

# Generate unique test user
test_email = f"test_{uuid.uuid4().hex[:8]}@mindrion.com"
test_password = "TestPass123!"
test_name = "Test Student"

print(f"\nTest User: {test_email} / {test_password}")
print("-" * 40)

# ===== TEST 1: Health Check =====
print("\n1. Health Check")
r = httpx.get(f"{BASE}/")
print_result("Server Status", r.status_code == 200, r.json())

# ===== TEST 2: Sign Up =====
print("\n2. User Sign Up")
r = httpx.post(f"{BASE}/auth/signup", json={
    "name": test_name,
    "email": test_email,
    "password": test_password,
})

if r.status_code == 200:
    data = r.json()
    token = data["token"]
    user = data["user"]
    print_result("Signup Success", True, {
        "user_id": user["id"][:8] + "...",
        "name": user["name"],
        "email": user["email"],
        "role": user["role"],
        "token": token[:20] + "...",
    })
else:
    print_result("Signup Failed", False, f"Status {r.status_code}: {r.text[:200]}")
    # Try signin in case user already exists
    print("\n   Trying signin instead...")
    r = httpx.post(f"{BASE}/auth/signin", json={
        "email": test_email,
        "password": test_password,
    })
    if r.status_code == 200:
        data = r.json()
        token = data["token"]
        user = data["user"]
        print_result("Signin Success", True, {
            "user_id": user["id"][:8] + "...",
            "name": user["name"],
            "email": user["email"],
        })
    else:
        print_result("Signin Failed", False, f"Status {r.status_code}: {r.text[:200]}")
        exit(1)

headers = {"Authorization": f"Bearer {token}"}

# ===== TEST 3: Duplicate Signup =====
print("\n3. Duplicate Signup (should fail)")
r = httpx.post(f"{BASE}/auth/signup", json={
    "name": test_name,
    "email": test_email,
    "password": test_password,
})
print_result("Duplicate Rejected", r.status_code == 400, r.json().get("detail", ""))

# ===== TEST 4: Sign In =====
print("\n4. User Sign In")
r = httpx.post(f"{BASE}/auth/signin", json={
    "email": test_email,
    "password": test_password,
})
if r.status_code == 200:
    data = r.json()
    print_result("Signin Success", True, {
        "user_id": data["user"]["id"][:8] + "...",
        "name": data["user"]["name"],
        "email": data["user"]["email"],
        "role": data["user"]["role"],
    })
    token = data["token"]  # Use fresh token
    headers = {"Authorization": f"Bearer {token}"}
else:
    print_result("Signin Failed", False, f"Status {r.status_code}: {r.text[:200]}")

# ===== TEST 5: Wrong Password =====
print("\n5. Wrong Password (should fail)")
r = httpx.post(f"{BASE}/auth/signin", json={
    "email": test_email,
    "password": "WrongPassword!",
})
print_result("Wrong Password Rejected", r.status_code == 401, r.json().get("detail", ""))

# ===== TEST 6: Non-existent User =====
print("\n6. Non-existent User (should fail)")
r = httpx.post(f"{BASE}/auth/signin", json={
    "email": "nonexistent@test.com",
    "password": "test123",
})
print_result("Non-existent Rejected", r.status_code == 401, r.json().get("detail", ""))

# ===== TEST 7: Profile Management - Quiz =====
print("\n7. Profile: Submit Quiz Result")
r = httpx.post(f"{BASE}/quiz/submit", headers=headers, json={
    "quiz_id": "test-quiz-1",
    "user_id": user["id"],
    "selected_answers": [1, 2, 0, 1, 2],
    "score": 3,
    "total_questions": 5,
    "question_analysis": {
        "q1": {"correct": True, "topic": "Algebra"},
        "q2": {"correct": True, "topic": "Physics"},
        "q3": {"correct": False, "topic": "Chemistry"},
        "q4": {"correct": True, "topic": "Vectors"},
        "q5": {"correct": False, "topic": "Calculus"},
    },
})
print_result("Quiz Submit", r.status_code == 200, r.json().get("message", ""))

# ===== TEST 8: Profile Management - DNA =====
print("\n8. Profile: Get Learning DNA")
r = httpx.get(f"{BASE}/dna/profile", headers=headers)
if r.status_code == 200:
    dna = r.json()
    print_result("DNA Profile", True, {
        "learning_speed": dna.get("learning_speed"),
        "confidence": dna.get("confidence_level"),
        "misconceptions": len(dna.get("misconceptions", [])),
        "forgetting_points": len(dna.get("forgetting_curve", [])),
    })
else:
    print_result("DNA Profile", False, f"Status {r.status_code}")

# ===== TEST 9: Dream Exam =====
print("\n9. Profile: Generate Dream Exam")
r = httpx.get(f"{BASE}/dream-exam/generate", headers=headers)
print_result("Dream Exam", r.status_code == 200, f"{len(r.json().get('questions', []))} questions")

# ===== TEST 10: Coach Plan =====
print("\n10. Profile: Generate Coach Plan")
r = httpx.post(f"{BASE}/coach/plan", headers=headers, json={"available_minutes": 30})
print_result("Coach Plan", r.status_code == 200, "plan generated")

# ===== TEST 11: Dashboard =====
print("\n11. Profile: Class Analytics")
r = httpx.get(f"{BASE}/dashboard/class-analytics", headers=headers)
if r.status_code == 200:
    dash = r.json()
    print_result("Dashboard", True, {
        "students": dash.get("total_students"),
        "avg_score": f"{dash.get('average_score', 0):.0%}",
        "struggling": dash.get("struggling_students"),
    })
else:
    print_result("Dashboard", False, f"Status {r.status_code}")

print("\n" + "=" * 60)
print("TEST SUMMARY")
print("=" * 60)
print(f"Test User Credentials:")
print(f"  Email:    {test_email}")
print(f"  Password: {test_password}")
print(f"  Name:     {test_name}")
print("=" * 60)
print("\nYou can use these credentials to test the Flutter app!")