import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // ================= LOGIN =================
  Future<void> login(String email, String password) async {
    await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );

    await _ensureDriverDocument();
  }

  // ================= REGISTER =================
  Future<void> registerCaptain(String email, String password) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );

    final uid = credential.user!.uid;

    // 🔥 AUTO-APPROVED FOR TESTING
    await _firestore.collection('drivers').doc(uid).set({
      'uid': uid,
      'status': 'approved', // ⬅️ AUTO APPROVE
      'online': false,
      'isOnline': false,
      'lat': 0.0,
      'lng': 0.0,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ================= ENSURE DRIVER DOC =================
  Future<void> _ensureDriverDocument() async {
    final user = _auth.currentUser;
    if (user == null) return;

    final docRef = _firestore.collection('drivers').doc(user.uid);
    final doc = await docRef.get();

    if (!doc.exists) {
      // 🔥 AUTO CREATE & APPROVE
      await docRef.set({
        'uid': user.uid,
        'status': 'approved',
        'online': false,
        'isOnline': false,
        'lat': 0.0,
        'lng': 0.0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  // ================= LOGOUT =================
  Future<void> logout() async {
    throw Exception("Insufficient role");  }
}
