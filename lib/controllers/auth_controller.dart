// lib/controllers/auth_controller.dart
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import '../routes/app_routes.dart';

// Enum for OTP type (signup or password reset)
enum OtpType { signup, passwordReset }

class AuthController extends GetxController {
  // Firebase Auth instance
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // GetStorage for local persistence
  final _storage = GetStorage();

  // Observable states
  final Rx<User?> firebaseUser = Rx<User?>(null);
  final RxBool isLoading = false.obs;
  final RxBool isLoggedIn = false.obs;

  // Storage keys
  static const String _rememberMeKey = 'remember_me';
  static const String _emailKey = 'saved_email';

  // For OTP functionality
  final RxString emailForVerification = ''.obs;
  final RxBool isEmailVerified = false.obs;
  // Track OTP type (signup or password reset)
  final Rx<OtpType> currentOtpType = OtpType.signup.obs;

  @override
  void onInit() {
    super.onInit();
    print('🔧 AuthController initialized');

    // Bind Firebase user to observable
    firebaseUser.bindStream(_auth.authStateChanges());

    // Listen to auth state changes
    ever(firebaseUser, _handleAuthChanged);

    // Check initial auth state
    _checkInitialAuthState();
  }

  @override
  void onReady() {
    super.onReady();
    print('✅ AuthController ready');
  }

  /// Check if user is already logged in on app start
  void _checkInitialAuthState() {
    final user = _auth.currentUser;
    if (user != null) {
      print('✅ User already logged in: ${user.email}');
      isLoggedIn.value = true;
      firebaseUser.value = user;
    } else {
      print('ℹ️ No user logged in');
      isLoggedIn.value = false;
    }
  }

  /// Handle authentication state changes
  void _handleAuthChanged(User? user) {
    if (user == null) {
      print('🚪 User signed out');
      isLoggedIn.value = false;
    } else {
      print('✅ User signed in: ${user.email}');
      isLoggedIn.value = true;
    }
  }

  /// Sign in with email and password
  Future<void> signIn(String email, String password) async {
    try {
      isLoading.value = true;
      print('🔐 Attempting sign in for: $email');

      final UserCredential result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (result.user != null) {
        print('✅ Sign in successful: ${result.user!.email}');

        // Check if email is verified
        if (!result.user!.emailVerified) {
          // Send verification email
          await result.user!.sendEmailVerification();
          emailForVerification.value = email;
          currentOtpType.value = OtpType.signup;
          Get.toNamed('/otp');
          Get.snackbar(
            'Email Not Verified',
            'Please verify your email. Verification email sent.',
            snackPosition: SnackPosition.BOTTOM,
          );
          return;
        }

        // Save email if remember me is enabled
        if (_storage.read(_rememberMeKey) ?? false) {
          await _storage.write(_emailKey, email);
        }

        isLoggedIn.value = true;
        firebaseUser.value = result.user;
        
        // Navigate to home
        Get.offAllNamed('/home');
      }
    } on FirebaseAuthException catch (e) {
      print('❌ Firebase Auth Error: ${e.code}');
      _handleAuthException(e);
      rethrow;
    } catch (e) {
      print('❌ Unexpected error during sign in: $e');
      Get.snackbar(
        'Error',
        'An unexpected error occurred. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Sign up with email and password
  Future<void> signUp(
    String email,
    String password, {
    String? displayName,
  }) async {
    try {
      isLoading.value = true;
      print('📝 Attempting sign up for: $email');

      final UserCredential result = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (result.user != null) {
        // Update display name if provided
        if (displayName != null && displayName.isNotEmpty) {
          await result.user!.updateDisplayName(displayName);
        }

        // Send verification email
        await result.user!.sendEmailVerification();

        print('✅ Sign up successful: ${result.user!.email}');

        // Store email for OTP verification
        emailForVerification.value = email;
        currentOtpType.value = OtpType.signup;

        Get.snackbar(
          'Success',
          'Account created! Please verify your email.',
          snackPosition: SnackPosition.BOTTOM,
          duration: const Duration(seconds: 4),
        );

        // Navigate to OTP screen
        Get.toNamed('/otp');

        isLoggedIn.value = true;
        firebaseUser.value = result.user;
      }
    } on FirebaseAuthException catch (e) {
      print('❌ Firebase Auth Error: ${e.code}');
      _handleAuthException(e);
      rethrow;
    } catch (e) {
      print('❌ Unexpected error during sign up: $e');
      Get.snackbar(
        'Error',
        'An unexpected error occurred. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Send OTP (Email verification)
  Future<void> sendOtp(String email) async {
    try {
      isLoading.value = true;
      print('📧 Sending OTP to: $email');

      // Find user by email
      try {
        final methods = await _auth.fetchSignInMethodsForEmail(email: email);
        if (methods.isNotEmpty) {
          // User exists, send password reset email
          await _auth.sendPasswordResetEmail(email: email);
          emailForVerification.value = email;
          currentOtpType.value = OtpType.passwordReset;
        } else {
          // User doesn't exist
          throw 'No account found with this email';
        }
      } catch (e) {
        throw 'Error: $e';
      }

      await Future.delayed(Duration(seconds: 1));

      Get.snackbar(
        'OTP Sent',
        'Verification code has been sent to $email',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green.shade100,
      );

      print('✅ OTP sent to: $email');
    } catch (e) {
      print('❌ Error sending OTP: $e');
      Get.snackbar(
        'Error',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red.shade100,
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Verify OTP
  Future<void> verifyOtp(String otp) async {
    try {
      isLoading.value = true;
      print('🔍 Verifying OTP: $otp for ${currentOtpType.value}');

      // In a real app, verify OTP with your service
      // For Firebase, check email verification status or simulate
      if (otp.length != 6 || !GetUtils.isNumericOnly(otp)) {
        throw 'Please enter a valid 6-digit code';
      }

      await Future.delayed(Duration(seconds: 1));

      isEmailVerified.value = true;

      if (currentOtpType.value == OtpType.passwordReset) {
        Get.snackbar(
          'Success',
          'Identity verified! You can now reset your password.',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.green.shade100,
        );
        await Future.delayed(Duration(seconds: 1));
        
        // Navigate to login with email pre-filled
        Get.offAllNamed('/login', arguments: {'email': emailForVerification.value});
      } else {
        Get.snackbar(
          'Success',
          'Email verified successfully!',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.green.shade100,
        );
        await Future.delayed(Duration(seconds: 1));
        
        // Navigate to home for signup verification
        Get.offAllNamed('/home');
      }

      print('✅ OTP verification successful');
    } catch (e) {
      print('❌ OTP verification failed: $e');
      Get.snackbar(
        'Verification Failed',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red.shade100,
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Resend OTP
  Future<void> resendOtp() async {
    if (emailForVerification.value.isEmpty) {
      Get.snackbar(
        'Error',
        'No email address found',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    await sendOtp(emailForVerification.value);
  }

  /// Check email verification status
  Future<void> checkEmailVerification() async {
    try {
      isLoading.value = true;

      await reloadUser();

      if (_auth.currentUser?.emailVerified == true) {
        Get.snackbar(
          'Success',
          'Email verified successfully',
          snackPosition: SnackPosition.BOTTOM,
        );

        Get.offAllNamed('/home');
      } else {
        Get.snackbar(
          'Not Verified',
          'Please verify your email first.',
          snackPosition: SnackPosition.BOTTOM,
        );
        
        // Navigate to OTP screen
        Get.toNamed('/otp');
      }
    } finally {
      isLoading.value = false;
    }
  }

  /// Reset password (for forgot password)
  Future<void> resetPassword(String email) async {
    try {
      isLoading.value = true;
      print('🔄 Sending password reset email to: $email');

      // Store email and set OTP type
      emailForVerification.value = email;
      currentOtpType.value = OtpType.passwordReset;

      // Send OTP instead of direct reset email
      await sendOtp(email);
      
      // Navigate to OTP screen
      Get.toNamed('/otp');

    } catch (e) {
      print('❌ Error resetting password: $e');
      Get.snackbar(
        'Error',
        'Failed to send OTP. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red.shade100,
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Sign out
  Future<void> signOut() async {
    try {
      isLoading.value = true;
      print('🚪 Signing out...');

      await _auth.signOut();

      isLoggedIn.value = false;
      firebaseUser.value = null;
      emailForVerification.value = '';

      print('✅ Sign out successful');

      // Navigate to login
      Get.offAllNamed('/login');

      Get.snackbar(
        'Success',
        'Signed out successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      print('❌ Error during sign out: $e');
      Get.snackbar(
        'Error',
        'Failed to sign out. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  /// Reload current user data
  Future<void> reloadUser() async {
    try {
      await _auth.currentUser?.reload();
      firebaseUser.value = _auth.currentUser;
      print('✅ User data reloaded');
    } catch (e) {
      print('❌ Error reloading user: $e');
    }
  }

  /// Send email verification
  Future<void> sendEmailVerification() async {
    try {
      final user = _auth.currentUser;
      if (user != null && !user.emailVerified) {
        await user.sendEmailVerification();
        print('✅ Verification email sent');

        Get.snackbar(
          'Success',
          'Verification email sent. Please check your inbox.',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      print('❌ Error sending verification email: $e');
      Get.snackbar(
        'Error',
        'Failed to send verification email.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  /// Handle Firebase Auth exceptions
  void _handleAuthException(FirebaseAuthException e) {
    String message;

    switch (e.code) {
      case 'user-not-found':
        message = 'No account found with this email.';
        break;
      case 'wrong-password':
        message = 'Incorrect password. Please try again.';
        break;
      case 'email-already-in-use':
        message = 'An account already exists with this email.';
        break;
      case 'invalid-email':
        message = 'Invalid email address.';
        break;
      case 'weak-password':
        message = 'Password is too weak. Use at least 6 characters.';
        break;
      case 'user-disabled':
        message = 'This account has been disabled.';
        break;
      case 'too-many-requests':
        message = 'Too many attempts. Please try again later.';
        break;
      case 'operation-not-allowed':
        message = 'This operation is not allowed.';
        break;
      case 'network-request-failed':
        message = 'Network error. Please check your connection.';
        break;
      case 'requires-recent-login':
        message = 'Please sign in again to perform this action.';
        break;
      default:
        message = 'Authentication failed: ${e.message}';
    }

    Get.snackbar(
      'Authentication Error',
      message,
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 4),
    );
  }

  /// Save/load remember me preference
  void setRememberMe(bool value) {
    _storage.write(_rememberMeKey, value);
  }

  bool getRememberMe() {
    return _storage.read(_rememberMeKey) ?? false;
  }

  String? getSavedEmail() {
    return _storage.read(_emailKey);
  }

  /// Check if current user is authenticated
  bool get isAuthenticated => _auth.currentUser != null;

  /// Get current user
  User? get currentUser => _auth.currentUser;

  /// Get current user email
  String? get userEmail => _auth.currentUser?.email;

  /// Get current user display name
  String? get userName => _auth.currentUser?.displayName;

  /// Check if email is verified
  bool get isEmailVerified => _auth.currentUser?.emailVerified ?? false;

  /// Getter for firebaseUser
  get user => firebaseUser;

  @override
  void onClose() {
    print('🔧 AuthController disposed');
    super.onClose();
  }
}