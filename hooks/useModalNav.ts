import { useCallback } from 'react';
import { router, useLocalSearchParams } from 'expo-router';
import { useModalContent } from '../contexts/WebModalContext';

/**
 * Leaves a screen that has nothing behind it (opened from a link, or after a
 * refresh) by rebuilding the usual path: My Plants, then the plant if known,
 * so the plant page gets its own back arrow too.
 */
export function leaveToPlant(plantId?: string) {
  router.replace('/');
  if (plantId) router.push(`/plant/${plantId}`);
}

/**
 * Returns a dismiss function that closes the modal if inside one, or goes
 * back if navigated normally. With no history to go back to, it falls back
 * to the plant page (or My Plants) instead of doing nothing.
 */
export function useModalDismiss(fallbackPlantId?: string) {
  const { isInModal, closeModal } = useModalContent();

  const dismiss = useCallback(() => {
    if (isInModal) {
      closeModal();
    } else if (router.canGoBack()) {
      router.back();
    } else {
      leaveToPlant(fallbackPlantId);
    }
  }, [isInModal, closeModal, fallbackPlantId]);

  return dismiss;
}

/**
 * Returns route params from either the modal context or expo-router's useLocalSearchParams.
 * When rendered inside a web modal, params come from the modal context.
 * When rendered as a normal page, params come from the URL.
 */
export function useModalParams<T extends Record<string, string>>(): T {
  const { isInModal, params } = useModalContent();
  const routeParams = useLocalSearchParams<T>();

  if (isInModal && Object.keys(params).length > 0) {
    return params as T;
  }

  return routeParams as T;
}

/**
 * Returns a navigate function that replaces router.replace when in a modal.
 * In a modal, it closes the modal and then navigates.
 * As a normal page, calls router.replace directly.
 */
export function useModalReplace() {
  const { isInModal, closeModal } = useModalContent();

  const replace = useCallback(
    (path: string) => {
      if (isInModal) {
        closeModal();
        // Small delay so modal closes before navigation
        setTimeout(() => router.push(path), 50);
      } else {
        router.replace(path);
      }
    },
    [isInModal, closeModal]
  );

  return replace;
}
