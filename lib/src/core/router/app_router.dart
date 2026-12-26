import 'package:ezer_fresh/src/core/providers/providers.dart';
import 'package:ezer_fresh/src/core/router/navigation_keys.dart';
import 'package:ezer_fresh/src/domain/models/category_model.dart';
import 'package:ezer_fresh/src/presentation/features/auth/views/login_screen.dart';
import 'package:ezer_fresh/src/presentation/features/cart/views/cart_screen.dart';
import 'package:ezer_fresh/src/presentation/features/cart/views/checkout_screen.dart';
import 'package:ezer_fresh/src/presentation/features/home/views/home_screen.dart';
import 'package:ezer_fresh/src/presentation/features/orders/views/orders_screen.dart';
import 'package:ezer_fresh/src/presentation/features/products/views/product_list_screen.dart';
import 'package:ezer_fresh/src/presentation/features/profile/views/create_profile_screen.dart';
import 'package:ezer_fresh/src/presentation/features/profile/views/profile_screen.dart';
import 'package:ezer_fresh/src/domain/models/product_model.dart';
import 'package:ezer_fresh/src/presentation/features/products/views/product_detail_screen.dart';
import 'package:ezer_fresh/src/presentation/widgets/scaffold_with_nested_navigation.dart';
import 'package:ezer_fresh/src/presentation/widgets/ezer_header_scaffold.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_dashboard_view.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_products_list_screen.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_orders_screen.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/admin_users_screen.dart';
import 'package:ezer_fresh/src/presentation/features/rider/views/rider_dashboard_screen.dart';
import 'package:ezer_fresh/src/presentation/features/rider/views/rider_history_screen.dart';
import 'package:ezer_fresh/src/presentation/features/admin/views/upload_product_screen.dart';
import 'package:ezer_fresh/src/presentation/features/onboarding/views/onboarding_screen.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class RouterNotifier extends ChangeNotifier {
  final Ref _ref;

  RouterNotifier(this._ref) {
    _ref.listen(authStateProvider, (_, __) => notifyListeners());
    _ref.listen(userRoleProvider, (_, __) => notifyListeners());
    _ref.listen(onboardingCompletedProvider, (_, __) => notifyListeners());
    _ref.listen(isProfileCompleteProvider, (_, __) => notifyListeners());
  }
}

final routerNotifierProvider = Provider<RouterNotifier>((ref) {
  return RouterNotifier(ref);
});

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = ref.watch(routerNotifierProvider);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: notifier,
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      final roleState = ref.read(userRoleProvider);
      final onboardingState = ref.read(onboardingCompletedProvider);

      final loc = state.matchedLocation;

      // 1. On web: skip onboarding entirely. Web is a guest-first,
      // browse-immediately experience — onboarding slideshows don't fit
      // website visitor expectations. We don't wait for onboardingState
      // to finish loading on web either, since we'll always skip it.
      if (!kIsWeb) {
        // Native: wait for onboarding state to load before acting.
        if (onboardingState.isLoading) return null;

        final isOnboardingCompleted = onboardingState.value ?? false;
        if (!isOnboardingCompleted) {
          if (loc != '/onboarding') return '/onboarding';
          return null;
        } else if (loc == '/onboarding') {
          return '/';
        }
      } else if (loc == '/onboarding') {
        // Web: never show onboarding.
        return '/home';
      }

      // 2. Wait for auth to be known before acting on it.
      if (authState.isLoading) {
        return null;
      }

      final isAuth = authState.value != null;

      // 3. Handle guest (unauthenticated) users
      if (!isAuth) {
        // Allow list for guests. Guests can browse the full app and will
        // only be prompted to sign in when they take an action that requires
        // it (e.g. tapping Checkout in the cart). The /orders and /profile
        // tabs show friendly "sign in" prompts — they must be reachable
        // without auth so the bottom nav works correctly for guests.
        final allowedGuestRoutes = [
          '/',
          '/login',
          '/home',
          '/cart',
          '/orders',
          '/profile',
          '/products',
          '/product-detail',
          '/all-products',
        ];

        final isAllowed = allowedGuestRoutes.contains(loc) ||
            loc.startsWith('/products/') ||
            loc.startsWith('/product-detail/');

        if (!isAllowed) {
          return '/login';
        }

        if (loc == '/') {
          return '/home';
        }

        return null;
      }

      // Check if profile completion is required
      final profileCompleteState = ref.read(isProfileCompleteProvider);
      if (profileCompleteState.isLoading || !profileCompleteState.hasValue) {
        return loc == '/' ? null : '/';
      }

      final isProfileComplete = profileCompleteState.value ?? false;
      if (!isProfileComplete) {
        if (loc != '/create-profile') {
          return '/create-profile';
        }
        return null;
      } else {
        // Allow editing profile when ?edit=true is passed
        final isEditMode = state.uri.queryParameters['edit'] == 'true';
        if (loc == '/create-profile' && !isEditMode) {
          final role = roleState.value ?? 'customer';
          if (role == 'admin') return '/admin';
          if (role == 'rider') return '/rider';
          return '/home';
        }
      }

      // 4. Handle authenticated users
      if (roleState.isLoading || !roleState.hasValue) {
        return loc == '/' ? null : '/';
      }

      final role = roleState.value;

      if (loc == '/login' || loc == '/') {
        if (role == 'admin') return '/admin';
        if (role == 'rider') return '/rider';
        return '/home';
      }

      // Role boundaries enforcement
      if (role == 'admin') {
        final allowedAdminRoutes = [
          '/admin',
          '/admin/products',
          '/admin/profile',
          '/admin/upload',
          '/admin/orders',
          '/admin/users',
          '/create-profile',
        ];
        
        final isAdminLoc = allowedAdminRoutes.any((route) => loc.startsWith(route)) ||
            loc.startsWith('/admin/products/') ||
            loc.startsWith('/product-detail') ||
            loc.startsWith('/products');
            
        if (!isAdminLoc) {
          return '/admin';
        }
      } else if (role == 'rider') {
        final isRiderLoc = loc.startsWith('/rider') || loc == '/create-profile';
        if (!isRiderLoc) {
          return '/rider';
        }
      } else if (role == 'customer') {
        if (loc.startsWith('/admin') || loc.startsWith('/rider')) {
          return '/home';
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(
          body: Center(child: CircularProgressIndicator(color: Colors.green)),
        ),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/create-profile',
        builder: (context, state) => const CreateProfileScreen(),
      ),
      GoRoute(
        path: '/checkout',
        builder: (context, state) => const CheckoutScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),

      // --- ADMIN SHELL ---
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            ScaffoldWithNestedNavigation(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin',
                builder: (context, state) => const EzerHeaderScaffold(
                  title: 'Home',
                  subtitle: 'Your shop today',
                  body: AdminOverviewTab(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin/orders',
                builder: (context, state) => const EzerHeaderScaffold(
                  title: 'Orders',
                  subtitle: 'Pack them and send them out',
                  body: AdminOrdersScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin/products',
                builder: (context, state) => const EzerHeaderScaffold(
                  title: 'Products',
                  subtitle: 'What customers can buy',
                  body: AdminProductsListScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin/users',
                builder: (context, state) => const EzerHeaderScaffold(
                  title: 'People',
                  subtitle: 'Customers, riders and managers',
                  body: AdminUsersScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin/profile',
                builder: (context, state) => const EzerHeaderScaffold(
                  title: 'My account',
                  subtitle: 'Your own details',
                  body: ProfileScreen(),
                ),
              ),
            ],
          ),
        ],
      ),

      // --- RIDER SHELL ---
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            ScaffoldWithNestedNavigation(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rider',
                builder: (context, state) => const EzerHeaderScaffold(
                  title: 'Deliveries',
                  subtitle: 'Active routes and pending orders',
                  body: RiderDashboardScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rider/history',
                builder: (context, state) => const EzerHeaderScaffold(
                  title: 'Trip History',
                  subtitle: 'Review your past deliveries',
                  body: RiderHistoryScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rider/profile',
                builder: (context, state) => const EzerHeaderScaffold(
                  title: 'Rider Profile',
                  subtitle: 'Personal info and performance',
                  body: ProfileScreen(),
                ),
              ),
            ],
          ),
        ],
      ),

      // --- CUSTOMER SHELL ---
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            ScaffoldWithNestedNavigation(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/cart',
                builder: (context, state) => const CartScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/orders',
                builder: (context, state) => const OrdersScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),

      // Standalone Pages
      GoRoute(
        path: '/admin/products/:productId/edit',
        builder: (context, state) {
          final productId = state.pathParameters['productId'];
          return UploadProductScreen(productId: productId);
        },
      ),
      GoRoute(
        path: '/admin/upload',
        builder: (context, state) {
          final extra = state.extra;
          final product = extra is Product ? extra : null;
          return UploadProductScreen(productToEdit: product);
        },
      ),
      GoRoute(
        path: '/products',
        builder: (context, state) {
          final category = state.extra as Category?;
          return ProductListScreen(category: category);
        },
      ),
      GoRoute(
        path: '/all-products',
        builder: (context, state) => const ProductListScreen(category: null),
      ),
      GoRoute(
        path: '/product-detail',
        // The product is passed in memory, so it is gone after a page refresh.
        redirect: (context, state) => state.extra is Product ? null : '/home',
        builder: (context, state) =>
            ProductDetailScreen(product: state.extra as Product),
      ),
    ],
  );
});
