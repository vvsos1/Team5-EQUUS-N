package com.feedhanjum.back_end.feedback.infra;

import com.feedhanjum.back_end.notification.service.InAppNotificationService;
import lombok.RequiredArgsConstructor;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Component
@RequiredArgsConstructor
public class FeedbackReportCreateScheduler {
    private final InAppNotificationService notificationService;

    @Scheduled(cron = "0 */5 * * * *")
    public void createFeedbackReport() {
        notificationService.createFeedbackReportNotifications();
    }
}
