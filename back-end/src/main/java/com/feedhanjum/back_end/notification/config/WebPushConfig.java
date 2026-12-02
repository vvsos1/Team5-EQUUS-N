package com.feedhanjum.back_end.notification.config;

import nl.martijndwars.webpush.PushAsyncService;
import org.bouncycastle.jce.provider.BouncyCastleProvider;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;

import java.security.GeneralSecurityException;
import java.security.Security;

@Profile({"dev", "prod", "lan"})
@Configuration
public class WebPushConfig {

    @Bean
    public PushAsyncService pushAsyncService(WebPushProperty webPushProperty) throws GeneralSecurityException {
        Security.addProvider(new BouncyCastleProvider());
        return new PushAsyncService(webPushProperty.getVapid().getPublicKey(), webPushProperty.getVapid().getPrivateKey(), webPushProperty.getSubject());
    }

}
