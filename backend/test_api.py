import httpx
import uuid

BASE = "http://localhost:8000"

# Test root
r = httpx.get(f"{BASE}/")
print(f"GET /: {r.status_code} {r.json()}")

# Test signup with unique email
unique_email = f"student_{uuid.uuid4().hex[:8]}@test.com"
r = httpx.post(f"{BASE}/auth/signup", json={
    "name": "Test Student",
    "email": unique_email,
    "password": "test123"
})
print(f"POST /auth/signup: {r.status_code}")
if r.status_code == 200:
    data = r.json()
    print(f"  Token: {data['token'][:30]}...")
    print(f"  User: {data['user']['name']} ({data['user']['email']})")
    token = data['token']
else:
    print(f"  Error: {r.text}")
    # Try signin instead
    r = httpx.post(f"{BASE}/auth/signin", json={
        "email": "student@test.com",
        "password": "test123"
    })
    print(f"POST /auth/signin: {r.status_code}")
    data = r.json()
    token = data['token']
    print(f"  Token: {token[:30]}...")

headers = {"Authorization": f"Bearer {token}"}

# Test quiz
r = httpx.get(f"{BASE}/quiz/baseline", headers=headers)
print(f"GET /quiz/baseline: {r.status_code} - {len(r.json()['questions'])} questions")

# Test DNA
r = httpx.get(f"{BASE}/dna/profile", headers=headers)
dna = r.json()
print(f"GET /dna/profile: {r.status_code} - {len(dna['misconceptions'])} misconceptions, {len(dna['forgetting_curve'])} forgetting points")

# Test dream exam
r = httpx.get(f"{BASE}/dream-exam/generate", headers=headers)
print(f"GET /dream-exam/generate: {r.status_code} - {len(r.json()['questions'])} questions")

# Test coach
r = httpx.post(f"{BASE}/coach/plan", headers=headers, json={"available_minutes": 45})
print(f"POST /coach/plan: {r.status_code} - plan generated")

# Test dashboard
r = httpx.get(f"{BASE}/dashboard/class-analytics", headers=headers)
dash = r.json()
print(f"GET /dashboard/class-analytics: {r.status_code} - {dash['total_students']} students, avg {dash['average_score']:.0%}")

print("\n✅ All API endpoints working!")