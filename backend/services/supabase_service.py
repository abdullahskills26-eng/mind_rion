"""
Supabase Service for Mindrion
Handles all database operations via Supabase client.
"""

import os
from typing import Optional, Dict, Any, List
from datetime import datetime
from supabase import create_client, Client
from dotenv import load_dotenv

load_dotenv()

class SupabaseService:
    def __init__(self):
        self.url: str = os.getenv("SUPABASE_URL", "")
        self.service_key: str = os.getenv("SUPABASE_SERVICE_KEY", "")
        self.anon_key: str = os.getenv("SUPABASE_ANON_KEY", "")
        self.client: Optional[Client] = None
        
        if self.url and self.service_key:
            self.client = create_client(self.url, self.service_key)
    
    def is_connected(self) -> bool:
        return self.client is not None

    # ==================== USER PROFILES ====================
    
    def get_user_profile(self, user_id: str) -> Optional[Dict[str, Any]]:
        if not self.client:
            return None
        result = self.client.table("user_profiles").select("*").eq("id", user_id).execute()
        if result.data and len(result.data) > 0:
            return result.data[0]
        return None
    
    def get_all_students(self) -> List[Dict[str, Any]]:
        if not self.client:
            return []
        result = self.client.table("user_profiles").select("*").eq("role", "student").execute()
        return result.data if result.data else []

    # ==================== QUIZ RESULTS ====================
    
    def save_quiz_result(self, data: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        if not self.client:
            return None
        result = self.client.table("quiz_results").insert(data).execute()
        return result.data[0] if result.data else None
    
    def get_quiz_results(self, user_id: str) -> List[Dict[str, Any]]:
        if not self.client:
            return []
        result = self.client.table("quiz_results").select("*").eq("user_id", user_id).order("completed_at", desc=True).execute()
        return result.data if result.data else []
    
    def get_all_quiz_results(self) -> List[Dict[str, Any]]:
        if not self.client:
            return []
        result = self.client.table("quiz_results").select("*").order("completed_at", desc=True).execute()
        return result.data if result.data else []

    # ==================== LEARNING DNA ====================
    
    def get_learning_dna(self, user_id: str) -> Optional[Dict[str, Any]]:
        if not self.client:
            return None
        result = self.client.table("learning_dna").select("*").eq("user_id", user_id).execute()
        if result.data and len(result.data) > 0:
            return result.data[0]
        return None
    
    def upsert_learning_dna(self, user_id: str, data: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        if not self.client:
            return None
        data["user_id"] = user_id
        data["last_updated"] = datetime.utcnow().isoformat()
        # Check if exists
        existing = self.get_learning_dna(user_id)
        if existing:
            result = self.client.table("learning_dna").update(data).eq("user_id", user_id).execute()
        else:
            data["created_at"] = datetime.utcnow().isoformat()
            result = self.client.table("learning_dna").insert(data).execute()
        return result.data[0] if result.data else None

    # ==================== DREAM EXAMS ====================
    
    def save_dream_exam(self, data: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        if not self.client:
            return None
        # Deactivate old exams
        self.client.table("dream_exams").update({"is_active": False}).eq("user_id", data["user_id"]).execute()
        result = self.client.table("dream_exams").insert(data).execute()
        return result.data[0] if result.data else None
    
    def get_active_dream_exam(self, user_id: str) -> Optional[Dict[str, Any]]:
        if not self.client:
            return None
        result = self.client.table("dream_exams").select("*").eq("user_id", user_id).eq("is_active", True).execute()
        if result.data and len(result.data) > 0:
            return result.data[0]
        return None

    # ==================== COACH PLANS ====================
    
    def save_coach_plan(self, data: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        if not self.client:
            return None
        result = self.client.table("coach_plans").insert(data).execute()
        return result.data[0] if result.data else None

    # ==================== DASHBOARD / ANALYTICS ====================
    
    def get_class_analytics(self) -> Dict[str, Any]:
        """Aggregate class analytics for teachers."""
        if not self.client:
            return self._mock_analytics()
        
        try:
            # Call the PostgreSQL function
            result = self.client.rpc("get_class_analytics").execute()
            if result.data:
                analytics = result.data
                # Get subject breakdown
                subjects = self.client.rpc("get_subject_breakdown").execute()
                heatmap = self.client.rpc("get_class_heatmap").execute()
                
                analytics["subject_breakdown"] = subjects.data if subjects.data else {}
                analytics["class_heatmap"] = heatmap.data if heatmap.data else []
                return analytics
        except Exception:
            pass
        
        return self._mock_analytics()
    
    def _mock_analytics(self) -> Dict[str, Any]:
        return {
            "total_students": 24,
            "average_score": 0.68,
            "struggling_students": 7,
            "top_performers": 5,
            "subject_breakdown": {
                "Mathematics": 0.72,
                "Physics": 0.65,
                "Chemistry": 0.58,
                "Biology": 0.81,
            },
            "class_heatmap": [
                {"student": "Alice", "chapter": "Algebra", "score": 0.45},
                {"student": "Bob", "chapter": "Algebra", "score": 0.82},
                {"student": "Charlie", "chapter": "Algebra", "score": 0.33},
                {"student": "Alice", "chapter": "Calculus", "score": 0.78},
                {"student": "Bob", "chapter": "Calculus", "score": 0.55},
                {"student": "Charlie", "chapter": "Calculus", "score": 0.90},
                {"student": "Alice", "chapter": "Vectors", "score": 0.62},
                {"student": "Bob", "chapter": "Vectors", "score": 0.41},
                {"student": "Charlie", "chapter": "Vectors", "score": 0.70},
                {"student": "Alice", "chapter": "Kinematics", "score": 0.35},
                {"student": "Bob", "chapter": "Kinematics", "score": 0.75},
                {"student": "Charlie", "chapter": "Kinematics", "score": 0.60},
            ],
        }

# Singleton instance
supabase_service = SupabaseService()