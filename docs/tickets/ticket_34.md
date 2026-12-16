
  # #34 Test Microsub endpoint against Aperture client in Docker (closed)     
                                                                              
  @lumenpink created 2026-09-21 22:14                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated Docker Compose environment to test Indieinabox as a     
  compliant Microsub server and client against Aperture or compliant Microsub 
  test suites.                                                                
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/aperture/docker-  
  compose.yml) running Aperture test suite or mock instance.                  
  2. Verify all Microsub server actions: channels, timeline, follow, unfollow,
  preview, search, mute, mark read.                                           
  3. Verify push subscription (WebSub / Web Push) notifications from Microsub 
  server to client.                                                           
  4. Independent execution: can be started and stopped without affecting other
  services.                                                                   

