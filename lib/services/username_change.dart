import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'firebase_database_service.dart';
import '../../config/localization.dart';

/// The paid "change username" dialog (KIVOO_USERNAME_PRICE, ladder agreed
/// with Youssef on 2026-12-02), shared by the profile screen and the
/// settings dialog.
///
/// The username picked at first sign-in is free. The FIRST change after
/// that is free too. Every change after that costs coins from
/// [FirebaseDatabaseService.usernameChangePrices]: 6000, 9000, 12000,
/// 16000, then +5000 each time. The charge and the rename land in one
/// Firestore transaction, so there is no half-state.
///
/// Returns the new (normalized) username on success, null when cancelled.
Future<String?> showUsernameChangeDialog(
  BuildContext context, {
  required String uid,
  required String currentName,
}) async {
  if (uid.isEmpty) return null;

  // Read the balance and the change count up front so the dialog shows the
  // real price before the user types anything. The transaction re-checks
  // everything; a failed read here just means the price line shows zeros.
  int balance = 0;
  int changeCount = 0;
  try {
    final data = await FirebaseDatabaseService.getUserProfileData(uid);
    final coins = data?['coins'];
    final changes = data?['username_changes'];
    if (coins is num) balance = coins.toInt();
    if (changes is num) changeCount = changes.toInt();
  } catch (_) {}
  final price = FirebaseDatabaseService.priceForUsernameChange(changeCount + 1);

  if (!context.mounted) return null;
  final controller = TextEditingController(text: currentName);

  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      var saving = false;
      String? errorText;
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text(
              AppLocalizations.tr3(
                'تغيير اسم المستخدم',
                'تغيير اسم المستخدم',
                'Change username',
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  price == 0
                      ? AppLocalizations.tr3(
                          'التغيير ده ببلاش 🎉',
                          'هذا التغيير مجاني 🎉',
                          'This change is free 🎉',
                        )
                      : AppLocalizations.tr3(
                          'التغيير ده هيكلف $price كوينز — رصيدك $balance',
                          'هذا التغيير سيكلف $price كوينز — رصيدك $balance',
                          'This change costs $price coins - your balance is $balance',
                        ),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: price == 0 ? Colors.green : Colors.deepOrange,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: controller,
                  maxLength: 20,
                  autofocus: true,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      FirebaseDatabaseService.usernameCharPattern,
                    ),
                  ],
                  textCapitalization: TextCapitalization.none,
                  autocorrect: false,
                  decoration: InputDecoration(
                    hintText: AppLocalizations.tr3(
                      'حروف إنجليزية وأرقام و _ بس',
                      'حروف إنجليزية وأرقام و _ بس',
                      'English letters, numbers and _ only',
                    ),
                  ),
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    errorText!,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: Text(AppLocalizations.tr3('إلغاء', 'إلغاء', 'Cancel')),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final cleaned =
                            FirebaseDatabaseService.normalizeUsername(
                              controller.text,
                            );
                        if (cleaned.isEmpty ||
                            !FirebaseDatabaseService.isValidUsername(cleaned)) {
                          setDialogState(
                            () => errorText = AppLocalizations.tr3(
                              'اسم المستخدم لازم يكون حروف إنجليزي وأرقام و _ بس، بدون مسافات أو رموز',
                              'اسم المستخدم لازم يكون حروف إنجليزية وأرقام و _ بس، بدون مسافات أو رموز',
                              'Username may only contain English letters, numbers and _, with no spaces or symbols',
                            ),
                          );
                          return;
                        }
                        if (cleaned ==
                            FirebaseDatabaseService.normalizeUsername(
                              currentName,
                            )) {
                          // No change: just close, no charge.
                          Navigator.pop(dialogContext);
                          return;
                        }
                        setDialogState(() {
                          saving = true;
                          errorText = null;
                        });
                        try {
                          await FirebaseDatabaseService.changeUsernameWithCoins(
                            uid: uid,
                            newName: cleaned,
                          );
                          // Best-effort OUTSIDE the transaction: the
                          // Firestore rules deny deletes on usernames/, so
                          // freeing the old name only works once the rules
                          // allow owner deletes. A failed release never
                          // blocks a successful rename.
                          await FirebaseDatabaseService
                              .releaseUsernameReservation(currentName, uid);
                          if (!dialogContext.mounted) return;
                          Navigator.pop(dialogContext, cleaned);
                        } on InsufficientCoinsException catch (e) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() {
                            saving = false;
                            errorText = AppLocalizations.tr3(
                              'مش معاك كوينز كفاية: محتاج ${e.price} ومعاك ${e.balance}',
                              'لا يوجد رصيد كوينز كافٍ: تحتاج ${e.price} ولديك ${e.balance}',
                              'Not enough coins: this change costs ${e.price} and you have ${e.balance}',
                            );
                          });
                        } on StateError catch (e) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() {
                            saving = false;
                            errorText = e.message.contains('taken')
                                ? AppLocalizations.tr3(
                                    'الاسم ده متاخد، اختار اسم تاني',
                                    'الاسم هذا محجوز، اختر اسمًا ثانيًا',
                                    'This username is already taken, choose another one',
                                  )
                                : e.message;
                          });
                        } catch (_) {
                          if (!dialogContext.mounted) return;
                          setDialogState(() {
                            saving = false;
                            errorText = AppLocalizations.tr3(
                              'تعذر تغيير الاسم، جرب تاني',
                              'ما تم تغيير الاسم، جرّب مرة ثانية',
                              'Could not change the username, try again',
                            );
                          });
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        price == 0
                            ? AppLocalizations.tr3('حفظ', 'حفظ', 'Save')
                            : AppLocalizations.tr3(
                                'ادفع $price 🪙 واحفظ',
                                'ادفع $price 🪙 واحفظ',
                                'Pay $price 🪙 & save',
                              ),
                      ),
              ),
            ],
          );
        },
      );
    },
  );
}
